// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Clin.sol";

contract ClinTest is Test {
    Clin clin;
    address bob = address(0xB0B);
    address carol = address(0xCA401);

    bytes32 constant AUDIT1 = keccak256("audit-1");
    bytes32 constant AUDIT2 = keccak256("audit-2");

    function setUp() public {
        clin = new Clin("MyClin", "MCLN", 1000e18, AUDIT1);
    }

    function test_Constructor_Valid() public {
        assertEq(clin.name(), "MyClin");
        assertEq(clin.symbol(), "MCLN");
        assertEq(clin.totalSupply(), 1000e18);
        assertEq(clin.balanceOf(address(this)), 1000e18);
        assertEq(clin.auditHash(), AUDIT1);
        assertEq(clin.creator(), address(this));
    }

    function test_Constructor_RevertsIfNoAudit() public {
        vm.expectRevert("Clin: audit required");
        new Clin("X", "X", 1000, bytes32(0));
    }

    function test_Constructor_RevertsIfZeroSupply() public {
        vm.expectRevert("Clin: zero supply");
        new Clin("X", "X", 0, AUDIT1);
    }

    function test_Mint_OnlyCreator() public {
        vm.prank(bob);
        vm.expectRevert("Clin: not creator");
        clin.mint(bob, 100e18, AUDIT2);
    }

    function test_Mint_RequiresAudit() public {
        vm.expectRevert("Clin: audit required");
        clin.mint(bob, 100e18, bytes32(0));
    }

    function test_Mint_Valid() public {
        clin.mint(bob, 100e18, AUDIT2);

        assertEq(clin.balanceOf(bob), 100e18);
        assertEq(clin.totalSupply(), 1100e18);
        assertEq(clin.auditHash(), AUDIT2);
    }

    function test_Mint_RevertsIfZeroAmount() public {
        vm.expectRevert("Clin: zero amount");
        clin.mint(bob, 0, AUDIT2);
    }

    function test_Mint_RevertsIfZeroRecipient() public {
        vm.expectRevert("Clin: mint to zero");
        clin.mint(address(0), 100e18, AUDIT2);
    }

    function test_Transfer_Valid() public {
        clin.transfer(bob, 100e18);
        assertEq(clin.balanceOf(bob), 100e18);
        assertEq(clin.balanceOf(address(this)), 900e18);
    }

    function test_Transfer_RevertsIfInsufficientBalance() public {
        vm.expectRevert("Clin: insufficient balance");
        clin.transfer(bob, 2000e18);
    }

    function test_Transfer_RevertsIfZeroRecipient() public {
        vm.expectRevert("Clin: transfer to zero");
        clin.transfer(address(0), 100e18);
    }
}
