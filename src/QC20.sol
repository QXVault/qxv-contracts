// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title QC20 — QXV token standard
/// @notice Token with PQC signature on every transfer. Replaces ERC-20.
/// @dev PQC precompile at address 0x0A verifies ML-DSA / Falcon signatures.
contract QC20 {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;
    uint256 public totalSupply;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(bytes32 => bool) public usedSignatures;

    address constant PQC_PRECOMPILE = address(0x0A);

    event Transfer(address indexed from, address indexed to, uint256 value, bytes32 pqcSigHash);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor(string memory _name, string memory _symbol, uint256 _totalSupply) {
        name = _name;
        symbol = _symbol;
        totalSupply = _totalSupply;
        balanceOf[msg.sender] = _totalSupply;
        emit Transfer(address(0), msg.sender, _totalSupply, bytes32(0));
    }

    function transfer(address to, uint256 value, bytes calldata pqcSig) external returns (bool) {
        bytes32 sigHash = keccak256(pqcSig);
        require(!usedSignatures[sigHash], "QC20: signature reused");
        require(verifyPqcSig(msg.sender, to, value, pqcSig), "QC20: invalid PQC signature");
        usedSignatures[sigHash] = true;

        _transfer(msg.sender, to, value);
        emit Transfer(msg.sender, to, value, sigHash);
        return true;
    }

    function approve(address spender, uint256 value) external returns (bool) {
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transferFrom(address from, address to, uint256 value, bytes calldata pqcSig) external returns (bool) {
        bytes32 sigHash = keccak256(pqcSig);
        require(!usedSignatures[sigHash], "QC20: signature reused");
        require(verifyPqcSig(from, to, value, pqcSig), "QC20: invalid PQC signature");
        require(allowance[from][msg.sender] >= value, "QC20: insufficient allowance");
        usedSignatures[sigHash] = true;
        allowance[from][msg.sender] -= value;
        emit Approval(from, msg.sender, allowance[from][msg.sender]);

        _transfer(from, to, value);
        emit Transfer(from, to, value, sigHash);
        return true;
    }

    function _transfer(address from, address to, uint256 value) internal {
        require(to != address(0), "QC20: transfer to zero");
        require(balanceOf[from] >= value, "QC20: insufficient balance");
        balanceOf[from] -= value;
        balanceOf[to] += value;
    }

    function verifyPqcSig(
        address from,
        address to,
        uint256 value,
        bytes calldata sig
    ) internal view returns (bool) {
        bytes memory input = abi.encode(from, to, value, sig);
        (bool success, bytes memory result) = PQC_PRECOMPILE.staticcall(input);
        if (!success || result.length < 32) {
            return false;
        }
        return abi.decode(result, (bool));
    }
}
