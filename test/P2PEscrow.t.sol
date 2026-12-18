// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/P2PEscrow.sol";
import "./MockERC20.sol";

contract P2PEscrowTest is Test {
    P2PEscrow escrow;
    MockERC20 usdc;

    address buyer = address(0xB0B);
    address seller = address(0x5E11E2);
    address arbiter = address(0xA2B);
    address treasury = address(0x77EA5);
    address alice = address(0xA11CE);

    bytes32 constant TRADE1 = keccak256("trade-1");
    bytes32 constant TRADE2 = keccak256("trade-2");

    uint16 constant FEE_BPS = 50; // 0.5%
    uint256 constant AMOUNT = 1000e18;

    function setUp() public {
        usdc = new MockERC20("USDC", "USDC", 1_000_000e18);
        escrow = new P2PEscrow(treasury, FEE_BPS);

        // give seller tokens and approve escrow
        usdc.transfer(seller, 10_000e18);
        vm.prank(seller);
        usdc.approve(address(escrow), type(uint256).max);
    }

    function _createTrade() internal {
        escrow.createTrade(TRADE1, buyer, seller, arbiter, address(usdc), AMOUNT);
    }

    function _createAndFund() internal {
        _createTrade();
        vm.prank(seller);
        escrow.fund(TRADE1);
    }

    // ---- deploy ----

    function test_Deploy_Valid() public {
        assertEq(escrow.admin(), address(this));
        assertEq(escrow.feeTreasury(), treasury);
        assertEq(escrow.feeBps(), FEE_BPS);
    }

    function test_Deploy_RevertsIfZeroTreasury() public {
        vm.expectRevert("P2PEscrow: zero treasury");
        new P2PEscrow(address(0), FEE_BPS);
    }

    function test_Deploy_RevertsIfFeeTooHigh() public {
        vm.expectRevert("P2PEscrow: fee too high");
        new P2PEscrow(treasury, 501);
    }

    // ---- createTrade ----

    function test_CreateTrade_Valid() public {
        _createTrade();
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(t.buyer, buyer);
        assertEq(t.seller, seller);
        assertEq(t.arbiter, arbiter);
        assertEq(t.amount, AMOUNT);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Created));
        assertEq(escrow.totalTrades(), 1);
    }

    function test_CreateTrade_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not admin");
        escrow.createTrade(TRADE1, buyer, seller, arbiter, address(usdc), AMOUNT);
    }

    function test_CreateTrade_RevertsIfEmptyId() public {
        vm.expectRevert("P2PEscrow: empty tradeId");
        escrow.createTrade(bytes32(0), buyer, seller, arbiter, address(usdc), AMOUNT);
    }

    function test_CreateTrade_RevertsIfExists() public {
        _createTrade();
        vm.expectRevert("P2PEscrow: trade exists");
        escrow.createTrade(TRADE1, buyer, seller, arbiter, address(usdc), AMOUNT);
    }

    function test_CreateTrade_RevertsIfBuyerEqualsSeller() public {
        vm.expectRevert("P2PEscrow: buyer=seller");
        escrow.createTrade(TRADE1, buyer, buyer, arbiter, address(usdc), AMOUNT);
    }

    function test_CreateTrade_RevertsIfArbiterIsBuyer() public {
        vm.expectRevert("P2PEscrow: arbiter is party");
        escrow.createTrade(TRADE1, buyer, seller, buyer, address(usdc), AMOUNT);
    }

    function test_CreateTrade_RevertsIfArbiterIsSeller() public {
        vm.expectRevert("P2PEscrow: arbiter is party");
        escrow.createTrade(TRADE1, buyer, seller, seller, address(usdc), AMOUNT);
    }

    function test_CreateTrade_RevertsIfZeroAmount() public {
        vm.expectRevert("P2PEscrow: zero amount");
        escrow.createTrade(TRADE1, buyer, seller, arbiter, address(usdc), 0);
    }

    // ---- fund ----

    function test_Fund_Valid() public {
        _createTrade();
        vm.prank(seller);
        escrow.fund(TRADE1);
        assertEq(usdc.balanceOf(address(escrow)), AMOUNT);
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Funded));
        assertGt(t.fundedAt, 0);
    }

    function test_Fund_RevertsIfNotFound() public {
        vm.prank(seller);
        vm.expectRevert("P2PEscrow: not found");
        escrow.fund(TRADE1);
    }

    function test_Fund_RevertsIfNotSeller() public {
        _createTrade();
        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not seller");
        escrow.fund(TRADE1);
    }

    function test_Fund_RevertsIfAlreadyFunded() public {
        _createAndFund();
        vm.prank(seller);
        vm.expectRevert("P2PEscrow: wrong status");
        escrow.fund(TRADE1);
    }

    // ---- release ----

    function test_Release_HappyPath() public {
        _createAndFund();

        uint256 buyerBefore = usdc.balanceOf(buyer);
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        vm.prank(seller);
        escrow.release(TRADE1);

        uint256 expectedFee = (AMOUNT * FEE_BPS) / 10000;
        uint256 expectedBuyer = AMOUNT - expectedFee;

        assertEq(usdc.balanceOf(buyer) - buyerBefore, expectedBuyer);
        assertEq(usdc.balanceOf(treasury) - treasuryBefore, expectedFee);
        assertEq(escrow.totalReleased(), 1);

        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Released));
    }

    function test_Release_RevertsIfNotFunded() public {
        _createTrade();
        vm.prank(seller);
        vm.expectRevert("P2PEscrow: not funded");
        escrow.release(TRADE1);
    }

    function test_Release_RevertsIfNotSellerOrAdmin() public {
        _createAndFund();
        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not seller or admin");
        escrow.release(TRADE1);
    }

    // ---- refund ----

    function test_Refund_Valid() public {
        _createAndFund();
        uint256 sellerBefore = usdc.balanceOf(seller);
        vm.prank(seller);
        escrow.refund(TRADE1);
        assertEq(usdc.balanceOf(seller) - sellerBefore, AMOUNT);
        assertEq(escrow.totalRefunded(), 1);
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Refunded));
    }

    function test_Refund_RevertsIfNotFunded() public {
        _createTrade();
        vm.prank(seller);
        vm.expectRevert("P2PEscrow: not funded");
        escrow.refund(TRADE1);
    }

    // ---- cancel ----

    function test_Cancel_Valid() public {
        _createTrade();
        vm.prank(seller);
        escrow.cancel(TRADE1);
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Refunded));
    }

    function test_Cancel_RevertsIfFunded() public {
        _createAndFund();
        vm.prank(seller);
        vm.expectRevert("P2PEscrow: wrong status");
        escrow.cancel(TRADE1);
    }

    // ---- dispute ----

    function test_Dispute_ByBuyer() public {
        _createAndFund();
        vm.prank(buyer);
        escrow.dispute(TRADE1);
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Disputed));
    }

    function test_Dispute_BySeller() public {
        _createAndFund();
        vm.prank(seller);
        escrow.dispute(TRADE1);
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Disputed));
    }

    function test_Dispute_RevertsIfNotParty() public {
        _createAndFund();
        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not party");
        escrow.dispute(TRADE1);
    }

    function test_Dispute_RevertsIfNotFunded() public {
        _createTrade();
        vm.prank(buyer);
        vm.expectRevert("P2PEscrow: not funded");
        escrow.dispute(TRADE1);
    }

    // ---- resolveDispute ----

    function test_ResolveDispute_Release() public {
        _createAndFund();
        vm.prank(buyer);
        escrow.dispute(TRADE1);

        uint256 buyerBefore = usdc.balanceOf(buyer);
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        vm.prank(arbiter);
        escrow.resolveDispute(TRADE1, P2PEscrow.Resolution.Release);

        uint256 expectedFee = (AMOUNT * FEE_BPS) / 10000;
        assertEq(usdc.balanceOf(buyer) - buyerBefore, AMOUNT - expectedFee);
        assertEq(usdc.balanceOf(treasury) - treasuryBefore, expectedFee);
        P2PEscrow.Trade memory t = escrow.getTrade(TRADE1);
        assertEq(uint8(t.status), uint8(P2PEscrow.Status.Resolved));
    }

    function test_ResolveDispute_Refund() public {
        _createAndFund();
        vm.prank(buyer);
        escrow.dispute(TRADE1);

        uint256 sellerBefore = usdc.balanceOf(seller);
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        vm.prank(arbiter);
        escrow.resolveDispute(TRADE1, P2PEscrow.Resolution.Refund);

        uint256 expectedFee = (AMOUNT * FEE_BPS) / 10000;
        assertEq(usdc.balanceOf(seller) - sellerBefore, AMOUNT - expectedFee);
        assertEq(usdc.balanceOf(treasury) - treasuryBefore, expectedFee);
    }

    function test_ResolveDispute_Split() public {
        _createAndFund();
        vm.prank(seller);
        escrow.dispute(TRADE1);

        uint256 buyerBefore = usdc.balanceOf(buyer);
        uint256 sellerBefore = usdc.balanceOf(seller);
        uint256 treasuryBefore = usdc.balanceOf(treasury);

        vm.prank(arbiter);
        escrow.resolveDispute(TRADE1, P2PEscrow.Resolution.Split);

        uint256 expectedFee = (AMOUNT * FEE_BPS) / 10000;
        uint256 remaining = AMOUNT - expectedFee;
        uint256 halfBuyer = remaining / 2;
        uint256 halfSeller = remaining - halfBuyer;

        assertEq(usdc.balanceOf(buyer) - buyerBefore, halfBuyer);
        assertEq(usdc.balanceOf(seller) - sellerBefore, halfSeller);
        assertEq(usdc.balanceOf(treasury) - treasuryBefore, expectedFee);
    }

    function test_ResolveDispute_RevertsIfNotArbiter() public {
        _createAndFund();
        vm.prank(buyer);
        escrow.dispute(TRADE1);

        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not arbiter");
        escrow.resolveDispute(TRADE1, P2PEscrow.Resolution.Release);
    }

    function test_ResolveDispute_RevertsIfNotDisputed() public {
        _createAndFund();
        vm.prank(arbiter);
        vm.expectRevert("P2PEscrow: not disputed");
        escrow.resolveDispute(TRADE1, P2PEscrow.Resolution.Release);
    }

    // ---- settings ----

    function test_SetFeeBps_Valid() public {
        escrow.setFeeBps(100);
        assertEq(escrow.feeBps(), 100);
    }

    function test_SetFeeBps_TooHigh() public {
        vm.expectRevert("P2PEscrow: fee too high");
        escrow.setFeeBps(501);
    }

    function test_SetFeeBps_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not admin");
        escrow.setFeeBps(100);
    }

    function test_SetFeeTreasury_Valid() public {
        address newT = address(0x99999);
        escrow.setFeeTreasury(newT);
        assertEq(escrow.feeTreasury(), newT);
    }

    function test_SetFeeTreasury_ZeroReverts() public {
        vm.expectRevert("P2PEscrow: zero treasury");
        escrow.setFeeTreasury(address(0));
    }

    function test_TransferAdmin() public {
        escrow.transferAdmin(alice);
        assertEq(escrow.admin(), alice);
    }

    function test_TransferAdmin_RevertsIfNotAdmin() public {
        vm.prank(alice);
        vm.expectRevert("P2PEscrow: not admin");
        escrow.transferAdmin(alice);
    }

    // ---- multiple trades ----

    function test_MultipleTrades_Independent() public {
        _createAndFund();

        escrow.createTrade(TRADE2, buyer, seller, arbiter, address(usdc), AMOUNT);
        vm.prank(seller);
        escrow.fund(TRADE2);

        vm.prank(seller);
        escrow.release(TRADE1);

        P2PEscrow.Trade memory t1 = escrow.getTrade(TRADE1);
        P2PEscrow.Trade memory t2 = escrow.getTrade(TRADE2);
        assertEq(uint8(t1.status), uint8(P2PEscrow.Status.Released));
        assertEq(uint8(t2.status), uint8(P2PEscrow.Status.Funded));
        assertEq(escrow.totalTrades(), 2);
        assertEq(escrow.totalReleased(), 1);
    }
}
