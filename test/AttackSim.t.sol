// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/QC20.sol";
import "../src/QC721.sol";
import "../src/wQXV.sol";
import "../src/Commitments.sol";
import "../src/PolicyRegistry.sol";
import "../src/P2PEscrow.sol";
import "../src/OfframpEscrow.sol";
import "./MockERC20.sol";

/// @notice Attacker: attempts reentrancy via receive() during QC721.transfer royalty payout
contract ReentrancyAttacker {
    QC721 public target;
    uint256 public tokenId;
    bool public attacking;
    bool public reentrancyAttempted;
    bool public reentrancySucceeded;

    constructor(QC721 _target) {
        target = _target;
    }

    function mintAndArm(uint256 _tokenId) external {
        tokenId = _tokenId;
        target.mint(_tokenId, keccak256("proof"), 1000);
    }

    function triggerTransfer(address to) external payable {
        attacking = true;
        target.transfer{value: msg.value}(tokenId, to, keccak256("transfer-proof"));
        attacking = false;
    }

    receive() external payable {
        if (attacking && !reentrancyAttempted) {
            reentrancyAttempted = true;
            try target.transfer(tokenId, address(this), keccak256("reentrant")) {
                reentrancySucceeded = true;
            } catch {
                reentrancySucceeded = false;
            }
        }
    }
}

/// @notice Malicious ERC20: callback during transfer/transferFrom to test wQXV/P2PEscrow reentrancy
contract MaliciousToken {
    string public name = "MAL";
    string public symbol = "MAL";
    uint8 public decimals = 18;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    address public target;
    bool public attacking;
    bool public reentrancyAttempted;
    bool public reentrancySucceeded;

    constructor(uint256 supply) {
        totalSupply = supply;
        balanceOf[msg.sender] = supply;
    }

    function setAttackTarget(address _target) external {
        target = _target;
    }

    function arm() external {
        attacking = true;
        reentrancyAttempted = false;
        reentrancySucceeded = false;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "MAL: balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        _tryReentrancy();
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(allowance[from][msg.sender] >= amount, "MAL: allowance");
        require(balanceOf[from] >= amount, "MAL: balance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        _tryReentrancy();
        return true;
    }

    function _tryReentrancy() internal {
        if (attacking && target != address(0) && !reentrancyAttempted) {
            reentrancyAttempted = true;
            // Attempt: call target again. Any call will do — we just check state safety.
            (bool ok, ) = target.call(abi.encodeWithSignature("release(address,address,uint256)", address(this), address(this), 1));
            reentrancySucceeded = ok;
        }
    }
}

contract AttackSimTest is Test {
    // System
    QC20 qc20;
    QC721 qc721;
    wQXV wqxv;
    Commitments commitments;
    PolicyRegistry policyRegistry;
    P2PEscrow p2pEscrow;
    OfframpEscrow offrampEscrow;

    // Actors
    address admin = address(0xAD);
    address bridge = address(0xB41D63);
    address treasury = address(0x77EA5);
    address buyer = address(0xB0B);
    address seller = address(0x5E11E2);
    address arbiter = address(0xA2B);
    address alice = address(0xA11CE);
    address attacker = address(0xBAD);

    uint256 constant SUPPLY = 1_000_000e18;

    function setUp() public {
        vm.startPrank(admin);

        qc20 = new QC20("QXV", "QXV", SUPPLY);
        qc721 = new QC721("QXV NFT", "QXVNFT");
        wqxv = new wQXV(bridge);
        commitments = new Commitments();
        policyRegistry = new PolicyRegistry();
        p2pEscrow = new P2PEscrow(treasury, 50);
        offrampEscrow = new OfframpEscrow(address(qc20));

        // Wire whitelists
        qc20.setEscrow(address(p2pEscrow), true);
        qc20.setEscrow(address(offrampEscrow), true);
        qc20.setEscrow(address(offrampEscrow), true);

        // Register 5 policy services (3/5 quorum)
        for (uint256 i = 0; i < 5; i++) {
            policyRegistry.registerService(keccak256(abi.encodePacked("svc-", i)));
        }

        vm.stopPrank();

        // Distribute supply for tests
        vm.mockCall(
            address(0x0A),
            abi.encode(admin, alice, uint256(1000e18), hex"a1"),
            abi.encode(true)
        );
        vm.prank(admin);
        qc20.transfer(alice, 1000e18, hex"a1");
    }

    // =============== 1. QC721 reentrancy attack ===============

    function test_Attack_QC721_ReentrancyBlocked() public {
        ReentrancyAttacker atk = new ReentrancyAttacker(qc721);
        atk.mintAndArm(1);

        vm.deal(address(this), 10 ether);
        atk.triggerTransfer{value: 1 ether}(buyer);

        // Attack was attempted (creator received royalty -> receive() fired -> tried to reenter)
        assertTrue(atk.reentrancyAttempted(), "attack not attempted");
        // Reentrancy failed because CEI already changed owner
        assertFalse(atk.reentrancySucceeded(), "reentrancy should have failed");
        // Final owner is buyer, not attacker
        assertEq(qc721.ownerOf(1), buyer);
    }

    // =============== 2. Malicious token in wQXV ===============

    function test_Attack_Wqxv_MaliciousTokenReentrancyBlocked() public {
        MaliciousToken mal = new MaliciousToken(1000e18);
        mal.setAttackTarget(address(wqxv));
        mal.arm();

        mal.approve(address(wqxv), 1000e18);
        wqxv.lock(address(mal), 100e18, keccak256("p"));

        assertTrue(mal.reentrancyAttempted(), "attack not attempted");
        assertFalse(mal.reentrancySucceeded(), "reentrancy should have failed");
        assertEq(wqxv.reserves(address(mal)), 100e18);
    }

    // =============== 3. Malicious token in P2PEscrow ===============

    function test_Attack_P2PEscrow_MaliciousTokenReentrancyBlocked() public {
        MaliciousToken mal = new MaliciousToken(10_000e18);
        mal.setAttackTarget(address(p2pEscrow));
        mal.arm();

        // Create trade with malicious token
        bytes32 tradeId = keccak256("mal-trade");
        vm.prank(admin);
        p2pEscrow.createTrade(tradeId, buyer, seller, arbiter, address(mal), 1000e18);

        // Fund escrow — attacker is seller's token, tries to reenter during transferFrom
        vm.prank(seller);
        mal.approve(address(p2pEscrow), 1000e18);
        // Transfer tokens to seller first
        vm.prank(seller);
        mal.transfer(seller, 0); // no-op to confirm
        // Actually: transfer to seller
        vm.prank(address(this));
        mal.transfer(seller, 1000e18);
        vm.prank(seller);
        mal.arm();
        vm.prank(seller);
        p2pEscrow.fund(tradeId);

        // Attack attempted (malicious token tried to call escrow.release)
        assertTrue(mal.reentrancyAttempted(), "attack not attempted");
        // Attack failed: reentrant call was rejected (not seller/admin)
        assertFalse(mal.reentrancySucceeded(), "reentrancy should have failed");
        // Trade state intact
        P2PEscrow.Trade memory t = p2pEscrow.getTrade(tradeId);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Funded));
    }

    // =============== 4. Signature reuse in QC20 ===============

    function test_Attack_QC20_SignatureReuseBlocked() public {
        bytes memory sig = hex"deadbeef";
        // Mock precompile to return true
        vm.mockCall(
            address(0x0A),
            abi.encode(admin, buyer, uint256(100e18), sig),
            abi.encode(true)
        );

        // First transfer works
        vm.prank(admin);
        qc20.transfer(buyer, 100e18, sig);
        assertEq(qc20.balanceOf(buyer), 100e18);

        // Attacker tries to reuse the same signature
        vm.prank(admin);
        vm.expectRevert("QC20: signature reused");
        qc20.transfer(buyer, 100e18, sig);
    }

    // =============== 5. Whitelist escape in QC20 ===============

    function test_Attack_QC20_WhitelistEscapeBlocked() public {
        // Attacker is not whitelisted
        assertFalse(qc20.escrowWhitelist(attacker));

        // Try to call escrowTransfer directly
        vm.prank(attacker);
        vm.expectRevert("QC20: not whitelisted escrow");
        qc20.escrowTransfer(attacker, 100e18);
    }

    function test_Attack_QC20_NoPQCNoTransfer() public {
        // Attacker tries to call transfer with garbage signature (precompile not mocked)
        vm.prank(alice);
        vm.expectRevert("QC20: invalid PQC signature");
        qc20.transfer(attacker, 100e18, hex"bad0");
    }

    function test_Attack_QC20_NonAdminCannotWhitelist() public {
        vm.prank(attacker);
        vm.expectRevert("QC20: not admin");
        qc20.setEscrow(attacker, true);
    }

    // =============== 6. Commitments double-reveal ===============

    function test_Attack_Commitments_DoubleRevealBlocked() public {
        vm.prank(admin);
        commitments.advanceEpoch(10);
        vm.prank(admin);
        commitments.publishCommitment(keccak256("C1"), 100);

        vm.prank(admin);
        commitments.markUsed(keccak256("C1"));

        vm.prank(admin);
        vm.expectRevert("Commitments: already used");
        commitments.markUsed(keccak256("C1"));
    }

    function test_Attack_Commitments_NonAdminCannotMarkUsed() public {
        vm.prank(admin);
        commitments.advanceEpoch(10);
        vm.prank(admin);
        commitments.publishCommitment(keccak256("C1"), 100);

        vm.prank(attacker);
        vm.expectRevert("Commitments: not admin");
        commitments.markUsed(keccak256("C1"));
    }

    function test_Attack_Commitments_NonAdminCannotAdvanceEpoch() public {
        vm.prank(attacker);
        vm.expectRevert("Commitments: not admin");
        commitments.advanceEpoch(1);
    }

    // =============== 7. PolicyRegistry threshold bypass ===============

    function test_Attack_PolicyRegistry_ThresholdBypassBlocked() public {
        // Try to register policy with threshold > number of active services
        vm.prank(admin);
        vm.expectRevert("PolicyRegistry: threshold exceeds quorum");
        policyRegistry.registerPolicy(keccak256("p"), keccak256("alex"), 6);
    }

    function test_Attack_PolicyRegistry_NonAdminCannotRegisterPolicy() public {
        vm.prank(attacker);
        vm.expectRevert("PolicyRegistry: not admin");
        policyRegistry.registerPolicy(keccak256("p"), keccak256("alex"), 3);
    }

    function test_Attack_PolicyRegistry_NonAdminCannotRemoveService() public {
        vm.prank(attacker);
        vm.expectRevert("PolicyRegistry: not admin");
        policyRegistry.removeService(keccak256("svc-0"));
    }

    // =============== 8. Admin takeover attempts ===============

    function test_Attack_P2PEscrow_NonAdminCannotCreateTrade() public {
        vm.prank(attacker);
        vm.expectRevert("P2PEscrow: not admin");
        p2pEscrow.createTrade(keccak256("t"), buyer, seller, arbiter, address(qc20), 100e18);
    }

    function test_Attack_P2PEscrow_NonAdminCannotChangeFee() public {
        vm.prank(attacker);
        vm.expectRevert("P2PEscrow: not admin");
        p2pEscrow.setFeeBps(500);
    }

    function test_Attack_P2PEscrow_NonArbiterCannotResolve() public {
        MockERC20 mockToken = new MockERC20("MOCK", "MOCK", 1_000_000e18);
        bytes32 tradeId = keccak256("t");
        vm.prank(admin);
        p2pEscrow.createTrade(tradeId, buyer, seller, arbiter, address(mockToken), 100e18);

        mockToken.transfer(seller, 1000e18);
        vm.prank(seller);
        mockToken.approve(address(p2pEscrow), 1000e18);
        vm.prank(seller);
        p2pEscrow.fund(tradeId);
        vm.prank(buyer);
        p2pEscrow.dispute(tradeId);

        vm.prank(attacker);
        vm.expectRevert("P2PEscrow: not arbiter");
        p2pEscrow.resolveDispute(tradeId, P2PEscrow.Resolution.Release);
    }

    // =============== 9. OfframpEscrow unauthorized ===============

    function test_Attack_OfframpEscrow_NonAdminCannotComplete() public {
        bytes32 reqId = keccak256("req");
        vm.prank(admin);
        offrampEscrow.create(reqId, alice, treasury, address(qc20), 100e18);

        vm.prank(attacker);
        vm.expectRevert("OfframpEscrow: not admin");
        offrampEscrow.complete(reqId);
    }

    function test_Attack_OfframpEscrow_NonAdminCannotRefund() public {
        bytes32 reqId = keccak256("req");
        vm.prank(admin);
        offrampEscrow.create(reqId, alice, treasury, address(qc20), 100e18);

        vm.prank(attacker);
        vm.expectRevert("OfframpEscrow: not admin");
        offrampEscrow.refund(reqId);
    }

    function test_Attack_OfframpEscrow_DoubleCompleteBlocked() public {
        bytes32 reqId = keccak256("req");
        vm.mockCall(
            address(0x0A),
            abi.encode(admin, address(offrampEscrow), uint256(200e18), hex"aa"),
            abi.encode(true)
        );
        vm.prank(admin);
        qc20.transfer(address(offrampEscrow), 200e18, hex"aa");
        vm.prank(admin);
        offrampEscrow.create(reqId, alice, treasury, address(qc20), 100e18);

        vm.prank(admin);
        offrampEscrow.complete(reqId);

        vm.prank(admin);
        vm.expectRevert("OfframpEscrow: wrong status");
        offrampEscrow.complete(reqId);
    }

    // =============== 10. wQXV bridge spoofing ===============

    function test_Attack_Wqxv_NonBridgeCannotMint() public {
        vm.prank(attacker);
        vm.expectRevert("wQXV: not bridge");
        wqxv.mint(attacker, address(qc20), 100e18, keccak256("p"));
    }

    function test_Attack_Wqxv_NonBridgeCannotRelease() public {
        vm.prank(attacker);
        vm.expectRevert("wQXV: not bridge");
        wqxv.release(attacker, address(qc20), 100e18);
    }

    function test_Attack_Wqxv_MintExceedingReservesBlocked() public {
        vm.prank(bridge);
        vm.expectRevert("wQXV: insufficient reserves");
        wqxv.mint(attacker, address(qc20), 100e18, keccak256("p"));
    }
}
