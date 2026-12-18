// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/wQXV.sol";
import "./MockERC20.sol";

contract wQXVTest is Test {
    wQXV wrapped;
    MockERC20 usdc;

    address bridge = address(0xB41D63);
    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    bytes32 constant PROOF = keccak256("proof");

    function setUp() public {
        usdc = new MockERC20("USDC", "USDC", 1_000_000e18);
        wrapped = new wQXV(bridge);
        usdc.transfer(alice, 10_000e18);
    }

    function test_Lock() public {
        vm.startPrank(alice);
        usdc.approve(address(wrapped), 100e18);
        wrapped.lock(address(usdc), 100e18, PROOF);
        vm.stopPrank();

        assertEq(wrapped.reserves(address(usdc)), 100e18);
        assertEq(usdc.balanceOf(address(wrapped)), 100e18);
    }

    function test_Lock_RevertsIfZeroAmount() public {
        vm.prank(alice);
        vm.expectRevert("wQXV: zero amount");
        wrapped.lock(address(usdc), 0, PROOF);
    }

    function test_Mint_OnlyBridge() public {
        vm.prank(alice);
        vm.expectRevert("wQXV: not bridge");
        wrapped.mint(alice, address(usdc), 100e18, PROOF);
    }

    function test_Mint_Valid() public {
        vm.startPrank(alice);
        usdc.approve(address(wrapped), 100e18);
        wrapped.lock(address(usdc), 100e18, PROOF);
        vm.stopPrank();

        vm.prank(bridge);
        wrapped.mint(bob, address(usdc), 100e18, PROOF);

        assertEq(wrapped.balances(bob, address(usdc)), 100e18);
        assertEq(wrapped.totalMinted(address(usdc)), 100e18);
    }

    function test_Mint_RevertsIfInsufficientReserves() public {
        vm.prank(bridge);
        vm.expectRevert("wQXV: insufficient reserves");
        wrapped.mint(bob, address(usdc), 100e18, PROOF);
    }

    function test_Burn() public {
        vm.startPrank(alice);
        usdc.approve(address(wrapped), 100e18);
        wrapped.lock(address(usdc), 100e18, PROOF);
        vm.stopPrank();

        vm.prank(bridge);
        wrapped.mint(bob, address(usdc), 100e18, PROOF);

        vm.prank(bob);
        wrapped.burn(address(usdc), 50e18);

        assertEq(wrapped.balances(bob, address(usdc)), 50e18);
        assertEq(wrapped.totalMinted(address(usdc)), 50e18);
    }

    function test_Burn_RevertsIfInsufficientBalance() public {
        vm.prank(bob);
        vm.expectRevert("wQXV: insufficient balance");
        wrapped.burn(address(usdc), 100e18);
    }

    function test_Release_OnlyBridge() public {
        vm.prank(alice);
        vm.expectRevert("wQXV: not bridge");
        wrapped.release(alice, address(usdc), 100e18);
    }

    function test_Release_Valid() public {
        vm.startPrank(alice);
        usdc.approve(address(wrapped), 100e18);
        wrapped.lock(address(usdc), 100e18, PROOF);
        vm.stopPrank();

        vm.prank(bridge);
        wrapped.mint(bob, address(usdc), 100e18, PROOF);

        vm.prank(bob);
        wrapped.burn(address(usdc), 100e18);

        vm.prank(bridge);
        wrapped.release(bob, address(usdc), 100e18);

        assertEq(wrapped.reserves(address(usdc)), 0);
        assertEq(usdc.balanceOf(bob), 100e18);
    }

    function test_Release_RevertsIfInsufficientReserves() public {
        vm.prank(bridge);
        vm.expectRevert("wQXV: insufficient liquidity");
        wrapped.release(alice, address(usdc), 100e18);
    }

    function test_ReservesMatchSupply() public {
        vm.startPrank(alice);
        usdc.approve(address(wrapped), 100e18);
        wrapped.lock(address(usdc), 100e18, PROOF);
        vm.stopPrank();

        vm.prank(bridge);
        wrapped.mint(bob, address(usdc), 100e18, PROOF);

        assertTrue(wrapped.reservesMatchSupply(address(usdc)));
    }

    function test_TransferBridge() public {
        address newBridge = address(0xB41D64);
        vm.prank(bridge);
        wrapped.transferBridge(newBridge);
        assertEq(wrapped.bridge(), newBridge);
    }
}
