// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title IERC20 — standard ERC20 interface
/// @dev Shared between wQXV, P2PEscrow, and other QXV contracts.
interface IERC20 {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}
