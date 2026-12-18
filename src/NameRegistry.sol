// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title NameRegistry — QXV @name registry
/// @notice Maps @name -> owner, phone hash, Merkle leaf, and per-chain addresses.
/// @dev Phone number is stored only as a hash. Merkle root is maintained off-chain
///      (by qxv-core pallet-name-registry) and published here by admin.
contract NameRegistry {
    struct NameRecord {
        address owner;
        bytes32 phoneHash;
        bytes32 merkleLeaf;
        uint64 registeredAt;
        bool phoneVerified;
        bool active;
    }

    address public admin;
    bytes32 public merkleRoot;

    mapping(bytes32 => NameRecord) public names;
    mapping(bytes32 => bytes32) public phoneToName;
    mapping(bytes32 => mapping(bytes32 => bytes32)) public addresses;

    event NameRegistered(bytes32 indexed nameHash, address indexed owner, bytes32 merkleLeaf);
    event PhoneVerified(bytes32 indexed nameHash, bytes32 phoneHash);
    event AddressUpdated(bytes32 indexed nameHash, bytes32 chainId, bytes32 addr);
    event MerkleRootUpdated(bytes32 oldRoot, bytes32 newRoot);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);

    modifier onlyAdmin() {
        require(msg.sender == admin, "NameRegistry: not admin");
        _;
    }

    modifier onlyOwnerOf(bytes32 nameHash) {
        require(names[nameHash].owner == msg.sender, "NameRegistry: not owner");
        _;
    }

    constructor() {
        admin = msg.sender;
    }

    /// @notice Register a unique @name.
    /// @param nameHash keccak256("alex") — unique name hash.
    /// @param phoneHash keccak256(phone) — never the raw phone number.
    /// @param merkleLeaf H(pubkey) — leaf in @name Merkle tree.
    function registerName(bytes32 nameHash, bytes32 phoneHash, bytes32 merkleLeaf) external {
        require(nameHash != bytes32(0), "NameRegistry: empty name");
        require(phoneHash != bytes32(0), "NameRegistry: empty phone");
        require(merkleLeaf != bytes32(0), "NameRegistry: empty leaf");
        require(names[nameHash].owner == address(0), "NameRegistry: name taken");
        require(phoneToName[phoneHash] == bytes32(0), "NameRegistry: phone taken");

        names[nameHash] = NameRecord({
            owner: msg.sender,
            phoneHash: phoneHash,
            merkleLeaf: merkleLeaf,
            registeredAt: uint64(block.timestamp),
            phoneVerified: false,
            active: true
        });
        phoneToName[phoneHash] = nameHash;

        emit NameRegistered(nameHash, msg.sender, merkleLeaf);
    }

    /// @notice Update per-chain addresses for a registered name. Only owner.
    function updateAddresses(
        bytes32 nameHash,
        bytes32[] calldata chainIds,
        bytes32[] calldata addrs
    ) external onlyOwnerOf(nameHash) {
        require(chainIds.length == addrs.length, "NameRegistry: length mismatch");
        for (uint256 i = 0; i < chainIds.length; i++) {
            addresses[nameHash][chainIds[i]] = addrs[i];
            emit AddressUpdated(nameHash, chainIds[i], addrs[i]);
        }
    }

    /// @notice Mark phone as verified. In production, called by SMS oracle callback.
    function verifyPhone(bytes32 nameHash) external onlyOwnerOf(nameHash) {
        require(names[nameHash].owner != address(0), "NameRegistry: not registered");
        names[nameHash].phoneVerified = true;
        emit PhoneVerified(nameHash, names[nameHash].phoneHash);
    }

    /// @notice Publish new Merkle root of @name tree (computed off-chain).
    function setMerkleRoot(bytes32 newRoot) external onlyAdmin {
        require(newRoot != bytes32(0), "NameRegistry: empty root");
        emit MerkleRootUpdated(merkleRoot, newRoot);
        merkleRoot = newRoot;
    }

    /// @notice Read address for a given name and chain.
    function getAddress(bytes32 nameHash, bytes32 chainId) external view returns (bytes32) {
        return addresses[nameHash][chainId];
    }

    /// @notice Transfer admin role.
    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "NameRegistry: zero admin");
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }
}
