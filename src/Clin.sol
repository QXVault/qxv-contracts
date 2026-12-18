// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Clin — quantum-clin template
/// @notice User-created token inside QXV ecosystem. Audit hash is mandatory at creation and on every mint.
contract Clin {
    address public creator;
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;
    uint256 public totalSupply;
    bytes32 public auditHash;

    mapping(address => uint256) public balanceOf;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Minted(address indexed to, uint256 amount, bytes32 newAuditHash);
    event AuditUpdated(bytes32 oldAuditHash, bytes32 newAuditHash);

    modifier onlyCreator() {
        require(msg.sender == creator, "Clin: not creator");
        _;
    }

    constructor(
        string memory _name,
        string memory _symbol,
        uint256 _totalSupply,
        bytes32 _auditHash
    ) {
        require(_auditHash != bytes32(0), "Clin: audit required");
        require(_totalSupply > 0, "Clin: zero supply");
        creator = msg.sender;
        name = _name;
        symbol = _symbol;
        totalSupply = _totalSupply;
        auditHash = _auditHash;
        balanceOf[msg.sender] = _totalSupply;
        emit Transfer(address(0), msg.sender, _totalSupply);
    }

    /// @notice Mint additional tokens. Only creator. Requires new audit hash.
    function mint(address to, uint256 amount, bytes32 newAuditHash) external onlyCreator {
        require(to != address(0), "Clin: mint to zero");
        require(amount > 0, "Clin: zero amount");
        require(newAuditHash != bytes32(0), "Clin: audit required");

        emit AuditUpdated(auditHash, newAuditHash);
        auditHash = newAuditHash;
        totalSupply += amount;
        balanceOf[to] += amount;

        emit Transfer(address(0), to, amount);
        emit Minted(to, amount, newAuditHash);
    }

    /// @notice Standard transfer.
    function transfer(address to, uint256 amount) external returns (bool) {
        require(to != address(0), "Clin: transfer to zero");
        require(balanceOf[msg.sender] >= amount, "Clin: insufficient balance");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        emit Transfer(msg.sender, to, amount);
        return true;
    }
}
