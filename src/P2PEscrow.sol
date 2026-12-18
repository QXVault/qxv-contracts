// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title P2PEscrow — QXV P2P escrow
/// @notice Seller funds escrow -> buyer pays fiat off-chain -> seller releases -> buyer gets QXV (minus platform fee).
///         If dispute -> arbiter (chosen by QRNG off-chain) resolves: Release / Refund / Split.
contract P2PEscrow {
    enum Status { Created, Funded, Released, Refunded, Disputed, Resolved }
    enum Resolution { Release, Refund, Split }

    struct Trade {
        address buyer;
        address seller;
        address arbiter;
        address token;
        uint256 amount;
        Status status;
        uint256 fundedAt;
    }

    address public admin;
    address public feeTreasury;
    uint16 public feeBps; // 50 = 0.5%, max 500 = 5%

    mapping(bytes32 => Trade) public trades;
    uint256 public totalTrades;
    uint256 public totalReleased;
    uint256 public totalRefunded;

    event TradeCreated(bytes32 indexed tradeId, address indexed buyer, address indexed seller, address arbiter, address token, uint256 amount);
    event TradeFunded(bytes32 indexed tradeId, uint256 amount, uint256 fundedAt);
    event TradeReleased(bytes32 indexed tradeId, uint256 amountToBuyer, uint256 feeToTreasury);
    event TradeRefunded(bytes32 indexed tradeId, uint256 amount);
    event TradeDisputed(bytes32 indexed tradeId, address indexed opener);
    event TradeResolved(bytes32 indexed tradeId, Resolution resolution, uint256 buyerAmount, uint256 sellerAmount, uint256 feeToTreasury);
    event FeeUpdated(uint16 oldFeeBps, uint16 newFeeBps);
    event FeeTreasuryUpdated(address indexed oldTreasury, address indexed newTreasury);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);

    modifier onlyAdmin() {
        require(msg.sender == admin, "P2PEscrow: not admin");
        _;
    }

    constructor(address _feeTreasury, uint16 _feeBps) {
        require(_feeTreasury != address(0), "P2PEscrow: zero treasury");
        require(_feeBps <= 500, "P2PEscrow: fee too high");
        admin = msg.sender;
        feeTreasury = _feeTreasury;
        feeBps = _feeBps;
    }

    function createTrade(
        bytes32 tradeId,
        address buyer,
        address seller,
        address arbiter,
        address token,
        uint256 amount
    ) external onlyAdmin {
        require(tradeId != bytes32(0), "P2PEscrow: empty tradeId");
        require(trades[tradeId].seller == address(0), "P2PEscrow: trade exists");
        require(buyer != address(0), "P2PEscrow: zero buyer");
        require(seller != address(0), "P2PEscrow: zero seller");
        require(arbiter != address(0), "P2PEscrow: zero arbiter");
        require(buyer != seller, "P2PEscrow: buyer=seller");
        require(arbiter != buyer && arbiter != seller, "P2PEscrow: arbiter is party");
        require(token != address(0), "P2PEscrow: zero token");
        require(amount > 0, "P2PEscrow: zero amount");

        trades[tradeId] = Trade({
            buyer: buyer,
            seller: seller,
            arbiter: arbiter,
            token: token,
            amount: amount,
            status: Status.Created,
            fundedAt: 0
        });
        totalTrades += 1;

        emit TradeCreated(tradeId, buyer, seller, arbiter, token, amount);
    }

    function fund(bytes32 tradeId) external {
        Trade storage t = trades[tradeId];
        require(t.seller != address(0), "P2PEscrow: not found");
        require(msg.sender == t.seller, "P2PEscrow: not seller");
        require(t.status == Status.Created, "P2PEscrow: wrong status");

        bool ok = IERC20(t.token).transferFrom(msg.sender, address(this), t.amount);
        require(ok, "P2PEscrow: transferFrom failed");

        t.status = Status.Funded;
        t.fundedAt = block.timestamp;
        emit TradeFunded(tradeId, t.amount, block.timestamp);
    }

    function release(bytes32 tradeId) external {
        Trade storage t = trades[tradeId];
        require(t.status == Status.Funded, "P2PEscrow: not funded");
        require(msg.sender == t.seller || msg.sender == admin, "P2PEscrow: not seller or admin");

        uint256 fee = (t.amount * feeBps) / 10000;
        uint256 toBuyer = t.amount - fee;

        t.status = Status.Released;
        totalReleased += 1;

        if (toBuyer > 0) {
            require(IERC20(t.token).transfer(t.buyer, toBuyer), "P2PEscrow: buyer transfer failed");
        }
        if (fee > 0) {
            require(IERC20(t.token).transfer(feeTreasury, fee), "P2PEscrow: fee transfer failed");
        }

        emit TradeReleased(tradeId, toBuyer, fee);
    }

    function refund(bytes32 tradeId) external {
        Trade storage t = trades[tradeId];
        require(t.status == Status.Funded, "P2PEscrow: not funded");
        require(msg.sender == t.seller || msg.sender == admin, "P2PEscrow: not seller or admin");

        t.status = Status.Refunded;
        totalRefunded += 1;

        require(IERC20(t.token).transfer(t.seller, t.amount), "P2PEscrow: refund transfer failed");
        emit TradeRefunded(tradeId, t.amount);
    }

    function cancel(bytes32 tradeId) external {
        Trade storage t = trades[tradeId];
        require(t.status == Status.Created, "P2PEscrow: wrong status");
        require(msg.sender == t.seller || msg.sender == admin, "P2PEscrow: not seller or admin");

        t.status = Status.Refunded;
        emit TradeRefunded(tradeId, 0);
    }

    function dispute(bytes32 tradeId) external {
        Trade storage t = trades[tradeId];
        require(t.status == Status.Funded, "P2PEscrow: not funded");
        require(msg.sender == t.buyer || msg.sender == t.seller, "P2PEscrow: not party");

        t.status = Status.Disputed;
        emit TradeDisputed(tradeId, msg.sender);
    }

    function resolveDispute(bytes32 tradeId, Resolution res) external {
        Trade storage t = trades[tradeId];
        require(t.status == Status.Disputed, "P2PEscrow: not disputed");
        require(msg.sender == t.arbiter, "P2PEscrow: not arbiter");

        t.status = Status.Resolved;

        uint256 fee = (t.amount * feeBps) / 10000;
        uint256 remaining = t.amount - fee;
        uint256 toBuyer = 0;
        uint256 toSeller = 0;

        if (res == Resolution.Release) {
            toBuyer = remaining;
        } else if (res == Resolution.Refund) {
            toSeller = remaining;
        } else {
            toBuyer = remaining / 2;
            toSeller = remaining - toBuyer;
        }

        if (toBuyer > 0) {
            require(IERC20(t.token).transfer(t.buyer, toBuyer), "P2PEscrow: buyer transfer failed");
        }
        if (toSeller > 0) {
            require(IERC20(t.token).transfer(t.seller, toSeller), "P2PEscrow: seller transfer failed");
        }
        if (fee > 0) {
            require(IERC20(t.token).transfer(feeTreasury, fee), "P2PEscrow: fee transfer failed");
        }

        emit TradeResolved(tradeId, res, toBuyer, toSeller, fee);
    }

    function setFeeBps(uint16 newFeeBps) external onlyAdmin {
        require(newFeeBps <= 500, "P2PEscrow: fee too high");
        emit FeeUpdated(feeBps, newFeeBps);
        feeBps = newFeeBps;
    }

    function setFeeTreasury(address newTreasury) external onlyAdmin {
        require(newTreasury != address(0), "P2PEscrow: zero treasury");
        emit FeeTreasuryUpdated(feeTreasury, newTreasury);
        feeTreasury = newTreasury;
    }

    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "P2PEscrow: zero admin");
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }

    function getTrade(bytes32 tradeId) external view returns (Trade memory) {
        return trades[tradeId];
    }
}
