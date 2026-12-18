// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title wQXV — wrapped assets with reserves
/// @notice Lock external asset -> bridge mints wQXV. Burn wQXV -> bridge releases asset.
/// @dev Only the trusted bridge can mint and release. Reserves must always back totalMinted.
import "./interfaces/IERC20.sol";

contract wQXV {
    address public bridge;

    mapping(address => uint256) public reserves;
    mapping(address => mapping(address => uint256)) public balances;
    mapping(address => uint256) public totalMinted;

    event Locked(address indexed user, address indexed asset, uint256 amount, bytes32 starkProof);
    event Minted(address indexed user, address indexed asset, uint256 amount, bytes32 starkProof);
    event Burned(address indexed user, address indexed asset, uint256 amount);
    event Released(address indexed user, address indexed asset, uint256 amount);
    event BridgeUpdated(address indexed oldBridge, address indexed newBridge);

    modifier onlyBridge() {
        require(msg.sender == bridge, "wQXV: not bridge");
        _;
    }

    constructor(address _bridge) {
        require(_bridge != address(0), "wQXV: zero bridge");
        bridge = _bridge;
    }

    function lock(address asset, uint256 amount, bytes32 starkProof) external {
        require(asset != address(0), "wQXV: zero asset");
        require(amount > 0, "wQXV: zero amount");
        bool ok = IERC20(asset).transferFrom(msg.sender, address(this), amount);
        require(ok, "wQXV: transferFrom failed");
        reserves[asset] += amount;
        emit Locked(msg.sender, asset, amount, starkProof);
    }

    function mint(address user, address asset, uint256 amount, bytes32 starkProof) external onlyBridge {
        require(asset != address(0), "wQXV: zero asset");
        require(amount > 0, "wQXV: zero amount");
        require(totalMinted[asset] + amount <= reserves[asset], "wQXV: insufficient reserves");
        balances[user][asset] += amount;
        totalMinted[asset] += amount;
        emit Minted(user, asset, amount, starkProof);
    }

    function burn(address asset, uint256 amount) external {
        require(balances[msg.sender][asset] >= amount, "wQXV: insufficient balance");
        balances[msg.sender][asset] -= amount;
        totalMinted[asset] -= amount;
        emit Burned(msg.sender, asset, amount);
    }

    function release(address user, address asset, uint256 amount) external onlyBridge {
        require(asset != address(0), "wQXV: zero asset");
        require(user != address(0), "wQXV: zero user");
        require(amount > 0, "wQXV: zero amount");
        require(reserves[asset] >= amount, "wQXV: insufficient liquidity");
        reserves[asset] -= amount;
        bool ok = IERC20(asset).transfer(user, amount);
        require(ok, "wQXV: transfer failed");
        emit Released(user, asset, amount);
    }

    function reservesMatchSupply(address asset) external view returns (bool) {
        return reserves[asset] >= totalMinted[asset];
    }

    function transferBridge(address newBridge) external onlyBridge {
        require(newBridge != address(0), "wQXV: zero bridge");
        emit BridgeUpdated(bridge, newBridge);
        bridge = newBridge;
    }
}
