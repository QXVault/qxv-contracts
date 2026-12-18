// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IQC20 {
    function escrowTransfer(address to, uint256 value) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title OfframpEscrow — QXV fiat off-ramp escrow
/// @notice QXV locked in escrow while partner pays fiat to user.
///         complete -> QXV to partner. refund -> QXV back to user.
/// @dev Must be whitelisted in QC20 via setEscrow(address(this), true).
contract OfframpEscrow {
    enum Status { Pending, Completed, Refunded }

    struct Escrow {
        address user;
        address partner;
        address qxvToken;
        uint256 qxvAmount;
        Status status;
        uint64 createdAt;
        uint64 closedAt;
    }

    address public admin;
    address public qxvTokenDefault;

    mapping(bytes32 => Escrow) public escrows;
    uint256 public totalEscrows;
    uint256 public totalCompleted;
    uint256 public totalRefunded;
    uint256 public totalEscrowedAmount;

    event EscrowCreated(
        bytes32 indexed requestId,
        address indexed user,
        address indexed partner,
        address qxvToken,
        uint256 qxvAmount,
        uint64 createdAt
    );
    event EscrowCompleted(bytes32 indexed requestId, address indexed partner, uint256 qxvAmount);
    event EscrowRefunded(bytes32 indexed requestId, address indexed user, uint256 qxvAmount);
    event QxvTokenDefaultUpdated(address indexed oldToken, address indexed newToken);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);

    modifier onlyAdmin() {
        require(msg.sender == admin, "OfframpEscrow: not admin");
        _;
    }

    constructor(address _qxvToken) {
        require(_qxvToken != address(0), "OfframpEscrow: zero token");
        admin = msg.sender;
        qxvTokenDefault = _qxvToken;
    }

    /// @notice Create an escrow record. QXV is assumed already transferred to this contract.
    /// @param requestId Unique off-ramp request id (from qxv-fiat-gateway).
    /// @param user @name hash of the user who is selling QXV.
    /// @param partner Partner address that will receive QXV on completion.
    /// @param qxvToken QXV token contract (usually qxvTokenDefault).
    /// @param qxvAmount Amount of QXV held in escrow.
    function create(
        bytes32 requestId,
        address user,
        address partner,
        address qxvToken,
        uint256 qxvAmount
    ) external onlyAdmin {
        require(requestId != bytes32(0), "OfframpEscrow: empty id");
        require(escrows[requestId].user == address(0), "OfframpEscrow: exists");
        require(user != address(0), "OfframpEscrow: zero user");
        require(partner != address(0), "OfframpEscrow: zero partner");
        require(qxvToken != address(0), "OfframpEscrow: zero token");
        require(qxvAmount > 0, "OfframpEscrow: zero amount");

        escrows[requestId] = Escrow({
            user: user,
            partner: partner,
            qxvToken: qxvToken,
            qxvAmount: qxvAmount,
            status: Status.Pending,
            createdAt: uint64(block.timestamp),
            closedAt: 0
        });
        totalEscrows += 1;
        totalEscrowedAmount += qxvAmount;

        emit EscrowCreated(requestId, user, partner, qxvToken, qxvAmount, uint64(block.timestamp));
    }

    /// @notice Complete: partner paid fiat, release QXV to partner.
    function complete(bytes32 requestId) external onlyAdmin {
        Escrow storage e = escrows[requestId];
        require(e.user != address(0), "OfframpEscrow: not found");
        require(e.status == Status.Pending, "OfframpEscrow: wrong status");

        e.status = Status.Completed;
        e.closedAt = uint64(block.timestamp);
        totalCompleted += 1;
        totalEscrowedAmount -= e.qxvAmount;

        bool ok = IQC20(e.qxvToken).escrowTransfer(e.partner, e.qxvAmount);
        require(ok, "OfframpEscrow: release failed");

        emit EscrowCompleted(requestId, e.partner, e.qxvAmount);
    }

    /// @notice Refund: partner failed, return QXV to user.
    function refund(bytes32 requestId) external onlyAdmin {
        Escrow storage e = escrows[requestId];
        require(e.user != address(0), "OfframpEscrow: not found");
        require(e.status == Status.Pending, "OfframpEscrow: wrong status");

        e.status = Status.Refunded;
        e.closedAt = uint64(block.timestamp);
        totalRefunded += 1;
        totalEscrowedAmount -= e.qxvAmount;

        bool ok = IQC20(e.qxvToken).escrowTransfer(e.user, e.qxvAmount);
        require(ok, "OfframpEscrow: refund failed");

        emit EscrowRefunded(requestId, e.user, e.qxvAmount);
    }

    function getEscrow(bytes32 requestId) external view returns (Escrow memory) {
        return escrows[requestId];
    }

    function setDefaultToken(address newToken) external onlyAdmin {
        require(newToken != address(0), "OfframpEscrow: zero token");
        emit QxvTokenDefaultUpdated(qxvTokenDefault, newToken);
        qxvTokenDefault = newToken;
    }

    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "OfframpEscrow: zero admin");
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }
}
