// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/QC20.sol";

contract QC20EscrowTest is Test {
    QC20 token;
    address escrow = address(0xE5C40);
    address partner = address(0x9A2);
    address alice = address(0xA11CE);

    function setUp() public {
        token = new QC20("QXV", "QXV", 1_000_000e18);
    }

    function test_AdminIsDeployer() public {
        assertEq(token.admin(), address(this));
    }

    function test_SetEscrow_Valid() public {
        token.setEscrow(escrow, true);
        assertTrue(token.escrowWhitelist(escrow));
    }

    function test_SetEscrow_Remove() public {
        token.setEscrow(escrow, true);
        token.setEscrow(escrow, false);
        assertFalse(token.escrowWhitelist(escrow));
    }

    function test_SetEscrow_ZeroReverts() public {
        vm.expectRevert("QC20: zero escrow");
        token.setEscrow(address(0), true);
    }

    function test_SetEscrow_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("QC20: not admin");
        token.setEscrow(escrow, true);
    }

    function test_EscrowTransfer_NotWhitelistedReverts() public {
        vm.prank(alice);
        vm.expectRevert("QC20: not whitelisted escrow");
        token.escrowTransfer(partner, 100e18);
    }

    function test_EscrowTransfer_WhitelistedWorks() public {
        // Fund the escrow first (simulate: user sends to escrow)
        token.setEscrow(escrow, true);
        // Send some tokens to escrow address via direct balance setup (mock)
        vm.prank(address(this));
        // We need to move tokens to escrow. Simplest: prank as this, use internal _transfer? No — just use deal or direct call.
        // Instead: use vm.store to set balanceOf[escrow].
        // Simpler: use transfer with mocked precompile.
        bytes memory sig = hex"deadbeef";
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), escrow, uint256(500e18), sig),
            abi.encode(true)
        );
        token.transfer(escrow, 500e18, sig);

        // Now escrow transfers to partner
        vm.prank(escrow);
        token.escrowTransfer(partner, 200e18);

        assertEq(token.balanceOf(partner), 200e18);
        assertEq(token.balanceOf(escrow), 300e18);
    }

    function test_EscrowTransfer_InsufficientBalanceReverts() public {
        token.setEscrow(escrow, true);
        vm.prank(escrow);
        vm.expectRevert("QC20: insufficient balance");
        token.escrowTransfer(partner, 100e18);
    }

    function test_EscrowTransfer_AfterRemoveReverts() public {
        token.setEscrow(escrow, true);
        token.setEscrow(escrow, false);
        vm.prank(escrow);
        vm.expectRevert("QC20: not whitelisted escrow");
        token.escrowTransfer(partner, 100e18);
    }

    function test_TransferAdmin() public {
        token.transferAdmin(alice);
        assertEq(token.admin(), alice);
    }

    function test_TransferAdmin_OnlyAdmin() public {
        vm.prank(alice);
        vm.expectRevert("QC20: not admin");
        token.transferAdmin(alice);
    }

    function test_TransferAdmin_ZeroReverts() public {
        vm.expectRevert("QC20: zero admin");
        token.transferAdmin(address(0));
    }
}
