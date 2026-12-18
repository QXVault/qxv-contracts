// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/QC20.sol";

contract QC20Test is Test {
    QC20 token;
    address bob = address(0xB0B);
    address carol = address(0xCA401);

    bytes constant SIG = hex"deadbeef";
    bytes constant SIG2 = hex"cafebabe";

    function setUp() public {
        token = new QC20("QXV", "QXV", 1_000_000e18);
    }

    function test_Constructor() public {
        assertEq(token.name(), "QXV");
        assertEq(token.symbol(), "QXV");
        assertEq(token.decimals(), 18);
        assertEq(token.totalSupply(), 1_000_000e18);
        assertEq(token.balanceOf(address(this)), 1_000_000e18);
    }

    function test_Approve() public {
        token.approve(bob, 100);
        assertEq(token.allowance(address(this), bob), 100);
    }

    function test_Transfer_RevertsWithoutPrecompile() public {
        // Precompile 0x0A not implemented in local EVM -> verifyPqcSig returns false
        vm.expectRevert("QC20: invalid PQC signature");
        token.transfer(bob, 100, SIG);
    }

    function test_Transfer_WithMockedPrecompile() public {
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), bob, uint256(100), SIG),
            abi.encode(true)
        );
        token.transfer(bob, 100, SIG);
        assertEq(token.balanceOf(bob), 100);
        assertEq(token.balanceOf(address(this)), 1_000_000e18 - 100);
    }

    function test_Transfer_SignatureReuseReverts() public {
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), bob, uint256(100), SIG),
            abi.encode(true)
        );
        token.transfer(bob, 100, SIG);
        vm.expectRevert("QC20: signature reused");
        token.transfer(bob, 100, SIG);
    }

    function test_Transfer_InsufficientBalance() public {
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), bob, uint256(2_000_000e18), SIG),
            abi.encode(true)
        );
        vm.expectRevert("QC20: insufficient balance");
        token.transfer(bob, 2_000_000e18, SIG);
    }

    function test_TransferFrom_RequiresAllowance() public {
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), bob, uint256(100), SIG),
            abi.encode(true)
        );
        vm.prank(bob);
        vm.expectRevert("QC20: insufficient allowance");
        token.transferFrom(address(this), bob, 100, SIG);
    }

    function test_TransferFrom_WithAllowance() public {
        token.approve(bob, 100);
        vm.mockCall(
            address(0x0A),
            abi.encode(address(this), carol, uint256(100), SIG),
            abi.encode(true)
        );
        vm.prank(bob);
        token.transferFrom(address(this), carol, 100, SIG);
        assertEq(token.balanceOf(carol), 100);
        assertEq(token.allowance(address(this), bob), 0);
    }
}
