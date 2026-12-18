// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/QC20.sol";
import "../src/OfframpEscrow.sol";

contract OfframpEscrowTest is Test {
    QC20 token;
    OfframpEscrow escrow;

    address user = address(0xA11CE);
    address partner = address(0x9A27);
    address alice = address(0xB0B);

    bytes32 constant REQ1 = keccak256("req-1");
    bytes32 constant REQ2 = keccak256("req-2");
    uint256 constant AMOUNT = 500e18;

    function setUp() public {
        token = new QC20("QXV", "QXV", 1_000_000e18);
        escrow = new OfframpEscrow(address(token));
        token.setEscrow(address(escrow), true);

        // fund escrow with QXV (simulate user transferring in before off-ramp)
        bytes memory sig = hex"cafebabe";
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), address(escrow), uint256(1000e18), sig),
            abi.encode(true)
        );
        token.transfer(address(escrow), 1000e18, sig);
    }

    function _create() internal {
        escrow.create(REQ1, user, partner, address(token), AMOUNT);
    }

    // ---- deploy ----

    function test_Deploy_Valid() public {
        assertEq(escrow.admin(), address(this));
        assertEq(escrow.qxvTokenDefault(), address(token));
        assertEq(escrow.totalEscrows(), 0);
    }

    function test_Deploy_ZeroTokenReverts() public {
        vm.expectRevert("OfframpEscrow: zero token");
        new OfframpEscrow(address(0));
    }

    // ---- create ----

    function test_Create_Valid() public {
        _create();
        OfframpEscrow.Escrow memory e = escrow.getEscrow(REQ1);
        assertEq(e.user, user);
        assertEq(e.partner, partner);
        assertEq(e.qxvAmount, AMOUNT);
        assertEq(uint8(e.status), uint8(OfframpEscrow.Status.Pending));
        assertGt(e.createdAt, 0);
        assertEq(escrow.totalEscrows(), 1);
        assertEq(escrow.totalEscrowedAmount(), AMOUNT);
    }

    function test_Create_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("OfframpEscrow: not admin");
        escrow.create(REQ1, user, partner, address(token), AMOUNT);
    }

    function test_Create_EmptyIdReverts() public {
        vm.expectRevert("OfframpEscrow: empty id");
        escrow.create(bytes32(0), user, partner, address(token), AMOUNT);
    }

    function test_Create_ExistsReverts() public {
        _create();
        vm.expectRevert("OfframpEscrow: exists");
        escrow.create(REQ1, user, partner, address(token), AMOUNT);
    }

    function test_Create_ZeroUserReverts() public {
        vm.expectRevert("OfframpEscrow: zero user");
        escrow.create(REQ1, address(0), partner, address(token), AMOUNT);
    }

    function test_Create_ZeroPartnerReverts() public {
        vm.expectRevert("OfframpEscrow: zero partner");
        escrow.create(REQ1, user, address(0), address(token), AMOUNT);
    }

    function test_Create_ZeroTokenReverts() public {
        vm.expectRevert("OfframpEscrow: zero token");
        escrow.create(REQ1, user, partner, address(0), AMOUNT);
    }

    function test_Create_ZeroAmountReverts() public {
        vm.expectRevert("OfframpEscrow: zero amount");
        escrow.create(REQ1, user, partner, address(token), 0);
    }

    // ---- complete ----

    function test_Complete_Valid() public {
        _create();
        escrow.complete(REQ1);

        assertEq(token.balanceOf(partner), AMOUNT);
        OfframpEscrow.Escrow memory e = escrow.getEscrow(REQ1);
        assertEq(uint8(e.status), uint8(OfframpEscrow.Status.Completed));
        assertEq(escrow.totalCompleted(), 1);
        assertEq(escrow.totalEscrowedAmount(), 0);
        assertGt(e.closedAt, 0);
    }

    function test_Complete_OnlyAdmin() public {
        _create();
        vm.prank(alice);
        vm.expectRevert("OfframpEscrow: not admin");
        escrow.complete(REQ1);
    }

    function test_Complete_NotFoundReverts() public {
        vm.expectRevert("OfframpEscrow: not found");
        escrow.complete(REQ1);
    }

    function test_Complete_AlreadyCompletedReverts() public {
        _create();
        escrow.complete(REQ1);
        vm.expectRevert("OfframpEscrow: wrong status");
        escrow.complete(REQ1);
    }

    function test_Complete_AfterRefundReverts() public {
        _create();
        escrow.refund(REQ1);
        vm.expectRevert("OfframpEscrow: wrong status");
        escrow.complete(REQ1);
    }

    // ---- refund ----

    function test_Refund_Valid() public {
        _create();
        escrow.refund(REQ1);

        assertEq(token.balanceOf(user), AMOUNT);
        OfframpEscrow.Escrow memory e = escrow.getEscrow(REQ1);
        assertEq(uint8(e.status), uint8(OfframpEscrow.Status.Refunded));
        assertEq(escrow.totalRefunded(), 1);
        assertEq(escrow.totalEscrowedAmount(), 0);
    }

    function test_Refund_OnlyAdmin() public {
        _create();
        vm.prank(alice);
        vm.expectRevert("OfframpEscrow: not admin");
        escrow.refund(REQ1);
    }

    function test_Refund_NotFoundReverts() public {
        vm.expectRevert("OfframpEscrow: not found");
        escrow.refund(REQ1);
    }

    function test_Refund_AfterCompleteReverts() public {
        _create();
        escrow.complete(REQ1);
        vm.expectRevert("OfframpEscrow: wrong status");
        escrow.refund(REQ1);
    }

    function test_Refund_AlreadyRefundedReverts() public {
        _create();
        escrow.refund(REQ1);
        vm.expectRevert("OfframpEscrow: wrong status");
        escrow.refund(REQ1);
    }

    // ---- multiple ----

    function test_MultipleEscrows_Independent() public {
        _create();
        escrow.create(REQ2, user, partner, address(token), 200e18);

        escrow.complete(REQ1);

        OfframpEscrow.Escrow memory e1 = escrow.getEscrow(REQ1);
        OfframpEscrow.Escrow memory e2 = escrow.getEscrow(REQ2);

        assertEq(uint8(e1.status), uint8(OfframpEscrow.Status.Completed));
        assertEq(uint8(e2.status), uint8(OfframpEscrow.Status.Pending));
        assertEq(escrow.totalCompleted(), 1);
        assertEq(escrow.totalEscrows(), 2);
        assertEq(escrow.totalEscrowedAmount(), 200e18);
    }

    // ---- settings ----

    function test_SetDefaultToken() public {
        address newToken = address(0x9999);
        escrow.setDefaultToken(newToken);
        assertEq(escrow.qxvTokenDefault(), newToken);
    }

    function test_SetDefaultToken_ZeroReverts() public {
        vm.expectRevert("OfframpEscrow: zero token");
        escrow.setDefaultToken(address(0));
    }

    function test_SetDefaultToken_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("OfframpEscrow: not admin");
        escrow.setDefaultToken(address(0x9999));
    }

    function test_TransferAdmin() public {
        escrow.transferAdmin(alice);
        assertEq(escrow.admin(), alice);
    }

    function test_TransferAdmin_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("OfframpEscrow: not admin");
        escrow.transferAdmin(alice);
    }

    function test_TransferAdmin_ZeroReverts() public {
        vm.expectRevert("OfframpEscrow: zero admin");
        escrow.transferAdmin(address(0));
    }
}
