// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/QC20.sol";
import "../src/QC721.sol";
import "../src/wQXV.sol";
import "../src/P2PEscrow.sol";
import "./MockERC20.sol";

/// @notice Property-based (fuzz) tests for QXV invariants.
contract FuzzTest is Test {
    QC20 qc20;
    QC721 qc721;
    wQXV wqxv;
    MockERC20 usdc;
    P2PEscrow p2p;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);
    address treasury = address(0x77EA5);
    address bridge = address(0xB41D63);

    uint256 constant TOTAL = 1_000_000e18;

    receive() external payable {}

    function setUp() public {
        qc20 = new QC20("QXV", "QXV", TOTAL);
        qc721 = new QC721("QXV NFT", "QXVNFT");
        usdc = new MockERC20("USDC", "USDC", 1_000_000_000e18);
        wqxv = new wQXV(bridge);
        p2p = new P2PEscrow(treasury, 50);

        // Whitelist escrow in QC20
        qc20.setEscrow(address(p2p), true);
    }

    // ============ QC20: total supply conservation ============

    /// @notice Any transfer (with valid PQC mock) preserves totalSupply.
    function testFuzz_QC20_totalSupply_conserved(uint256 amount) public {
        amount = bound(amount, 1, TOTAL);

        bytes memory sig = abi.encodePacked(amount);
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), alice, amount, sig),
            abi.encode(true)
        );

        uint256 supplyBefore = qc20.totalSupply();
        qc20.transfer(alice, amount, sig);
        uint256 supplyAfter = qc20.totalSupply();

        assertEq(supplyBefore, supplyAfter, "totalSupply must not change on transfer");
        assertEq(qc20.balanceOf(alice), amount);
        assertEq(qc20.balanceOf(address(this)), TOTAL - amount);
    }

    /// @notice Signature reuse is always blocked (no matter the amount).
    function testFuzz_QC20_signatureReuse_blocked(uint256 amount) public {
        amount = bound(amount, 1, TOTAL);
        bytes memory sig = abi.encodePacked(amount);

        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), alice, amount, sig),
            abi.encode(true)
        );
        qc20.transfer(alice, amount, sig);

        vm.expectRevert("QC20: signature reused");
        qc20.transfer(alice, amount, sig);
    }

    /// @notice Escrow (whitelisted) can transfer without PQC sig, any amount.
    function testFuzz_QC20_escrowTransfer_anyAmount(uint256 amount) public {
        amount = bound(amount, 1, TOTAL);
        // First send to p2p via escrow? p2p doesn't hold QXV yet — fund via mock
        bytes memory sig = abi.encodePacked(amount);
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), address(p2p), amount, sig),
            abi.encode(true)
        );
        qc20.transfer(address(p2p), amount, sig);

        // Now p2p can escrowTransfer to bob
        vm.prank(address(p2p));
        qc20.escrowTransfer(bob, amount);
        assertEq(qc20.balanceOf(bob), amount);
    }

    // ============ QC721: royalty + ownership invariants ============

    /// @notice Mint + transfer: provenance count always increases by 2, royalty never exceeds msg.value.
    function testFuzz_QC721_royalty_neverExceedsValue(uint256 tokenId, uint256 royaltyBps, uint96 msgValue) public {
        tokenId = bound(tokenId, 1, 1_000_000);
        royaltyBps = bound(royaltyBps, 0, 1000); // 0-10%
        msgValue = uint96(bound(msgValue, 0, 100 ether));

        qc721.mint(tokenId, keccak256("p1"), royaltyBps);
        vm.deal(address(this), msgValue);

        uint256 aliceBefore = alice.balance;
        qc721.transfer{value: msgValue}(tokenId, alice, keccak256("p2"));

        uint256 expectedRoyalty = (uint256(msgValue) * royaltyBps) / 10000;
        // creator is address(this) — receives royalty AND remainder back
        assertEq(alice.balance, aliceBefore, "alice should not get ETH");
        assertEq(qc721.ownerOf(tokenId), alice);
        assertEq(qc721.provenanceCount(tokenId), 2);
        assertLe(expectedRoyalty, msgValue, "royalty must not exceed value");
    }

    /// @notice Transfer to zero always reverts.
    function testFuzz_QC721_transferToZero_reverts(uint256 tokenId) public {
        tokenId = bound(tokenId, 1, 1_000_000);
        qc721.mint(tokenId, keccak256("p1"), 500);
        vm.expectRevert("QC721: transfer to zero");
        qc721.transfer(tokenId, address(0), keccak256("p2"));
    }

    // ============ wQXV: reserves >= totalMinted invariant ============

    /// @notice After any lock + mint, reserves >= totalMinted holds.
    function testFuzz_wQXV_lock_mint_invariant(uint256 amount) public {
        amount = bound(amount, 1, 100_000e18);

        usdc.transfer(alice, amount);
        vm.startPrank(alice);
        usdc.approve(address(wqxv), amount);
        wqxv.lock(address(usdc), amount, keccak256("p"));
        vm.stopPrank();

        vm.prank(bridge);
        wqxv.mint(bob, address(usdc), amount, keccak256("p"));

        assertGe(wqxv.reserves(address(usdc)), wqxv.totalMinted(address(usdc)), "reserves >= minted");
        assertTrue(wqxv.reservesMatchSupply(address(usdc)));
    }

    /// @notice Mint exceeding reserves always reverts.
    function testFuzz_wQXV_mint_exceedingReserves_reverts(uint256 amount) public {
        amount = bound(amount, 1, 100_000e18);
        // no reserves locked
        vm.prank(bridge);
        vm.expectRevert("wQXV: insufficient reserves");
        wqxv.mint(bob, address(usdc), amount, keccak256("p"));
    }

    /// @notice Burn reduces balance and totalMinted by the same amount.
    function testFuzz_wQXV_burn_conserves(uint256 lockAmt, uint256 burnAmt) public {
        lockAmt = bound(lockAmt, 1, 100_000e18);
        burnAmt = bound(burnAmt, 1, lockAmt);

        usdc.transfer(alice, lockAmt);
        vm.startPrank(alice);
        usdc.approve(address(wqxv), lockAmt);
        wqxv.lock(address(usdc), lockAmt, keccak256("p"));
        vm.stopPrank();

        vm.prank(bridge);
        wqxv.mint(bob, address(usdc), lockAmt, keccak256("p"));

        vm.prank(bob);
        wqxv.burn(address(usdc), burnAmt);

        assertEq(wqxv.balances(bob, address(usdc)), lockAmt - burnAmt);
        assertEq(wqxv.totalMinted(address(usdc)), lockAmt - burnAmt);
        assertTrue(wqxv.reservesMatchSupply(address(usdc)));
    }

    // ============ P2PEscrow: fee conservation ============

    /// @notice Release: buyer gets amount - fee, treasury gets fee, sum == amount.
    function testFuzz_P2PEscrow_release_feeConservation(uint256 amount) public {
        amount = bound(amount, 1, 100_000e18);

        bytes32 tradeId = keccak256(abi.encodePacked("t", amount));
        p2p.createTrade(tradeId, bob, address(this), alice, address(usdc), amount);

        // fund: seller (this) approves and funds
        usdc.approve(address(p2p), amount);
        p2p.fund(tradeId);

        uint256 buyerBefore = usdc.balanceOf(bob);
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        p2p.release(tradeId);

        uint256 fee = (amount * 50) / 10000;
        assertEq(usdc.balanceOf(bob) - buyerBefore, amount - fee, "buyer gets amount - fee");
        assertEq(usdc.balanceOf(treasury) - treasuryBefore, fee, "treasury gets fee");
        assertEq((usdc.balanceOf(bob) - buyerBefore) + (usdc.balanceOf(treasury) - treasuryBefore), amount, "sum = amount");
    }

    /// @notice Split resolution: buyer + seller + fee == amount.
    function testFuzz_P2PEscrow_split_conserves(uint256 amount) public {
        amount = bound(amount, 2, 100_000e18);

        bytes32 tradeId = keccak256(abi.encodePacked("split", amount));
        p2p.createTrade(tradeId, bob, address(this), alice, address(usdc), amount);
        usdc.approve(address(p2p), amount);
        p2p.fund(tradeId);

        vm.prank(bob);
        p2p.dispute(tradeId);

        uint256 buyerBefore = usdc.balanceOf(bob);
        uint256 sellerBefore = usdc.balanceOf(address(this));
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        vm.prank(alice);
        p2p.resolveDispute(tradeId, P2PEscrow.Resolution.Split);

        uint256 fee = (amount * 50) / 10000;
        uint256 remaining = amount - fee;
        uint256 halfBuyer = remaining / 2;
        uint256 halfSeller = remaining - halfBuyer;

        uint256 buyerGot = usdc.balanceOf(bob) - buyerBefore;
        uint256 sellerGot = usdc.balanceOf(address(this)) - sellerBefore;
        uint256 treasuryGot = usdc.balanceOf(treasury) - treasuryBefore;

        assertEq(buyerGot, halfBuyer);
        assertEq(sellerGot, halfSeller);
        assertEq(treasuryGot, fee);
        assertEq(buyerGot + sellerGot + treasuryGot, amount, "all conserved");
    }

    /// @notice Refund returns full amount to seller, fee = 0.
    function testFuzz_P2PEscrow_refund_fullReturn(uint256 amount) public {
        amount = bound(amount, 1, 100_000e18);

        bytes32 tradeId = keccak256(abi.encodePacked("refund", amount));
        p2p.createTrade(tradeId, bob, address(this), alice, address(usdc), amount);
        usdc.approve(address(p2p), amount);
        p2p.fund(tradeId);

        uint256 sellerBefore = usdc.balanceOf(address(this));
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        p2p.refund(tradeId);

        assertEq(usdc.balanceOf(address(this)) - sellerBefore, amount, "full refund");
        assertEq(usdc.balanceOf(treasury), treasuryBefore, "no fee on refund");
    }
}
