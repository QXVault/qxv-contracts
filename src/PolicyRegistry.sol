// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title PolicyRegistry — QXV AI agent policy registry
/// @notice Stores policy_hash, owner, threshold, and active flag for AI agents.
/// @dev Contract-level layer for invariant I4 (policy necessity).
///      Full policy lives off-chain in qxv-policy-service. On-chain — only hash + metadata.
contract PolicyRegistry {
    struct Policy {
        bytes32 ownerName;
        uint8 minThreshold;
        uint64 registeredAt;
        bool active;
    }

    address public admin;
    mapping(bytes32 => Policy) public policies;
    mapping(bytes32 => bool) public policyServices; // serviceId -> active
    uint256 public activeServiceCount;
    uint256 public totalPolicies;

    event PolicyRegistered(
        bytes32 indexed policyHash,
        bytes32 indexed ownerName,
        uint8 minThreshold
    );
    event PolicyDeactivated(bytes32 indexed policyHash);
    event ServiceRegistered(bytes32 indexed serviceId);
    event ServiceRemoved(bytes32 indexed serviceId);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);

    modifier onlyAdmin() {
        require(msg.sender == admin, "PolicyRegistry: not admin");
        _;
    }

    constructor() {
        admin = msg.sender;
    }

    /// @notice Register a new policy. Only admin (after off-chain audit).
    /// @param policyHash H(policy_json) — keccak256 of off-chain policy.
    /// @param ownerName Hash of @name (keccak256("alex")).
    /// @param minThreshold Minimum quorum signatures (e.g. 3 of 5).
    function registerPolicy(
        bytes32 policyHash,
        bytes32 ownerName,
        uint8 minThreshold
    ) external onlyAdmin {
        require(policyHash != bytes32(0), "PolicyRegistry: empty hash");
        require(ownerName != bytes32(0), "PolicyRegistry: empty owner");
        require(minThreshold >= 1, "PolicyRegistry: threshold too low");
        require(minThreshold <= activeServiceCount, "PolicyRegistry: threshold exceeds quorum");
        require(!policies[policyHash].active, "PolicyRegistry: already active");

        policies[policyHash] = Policy({
            ownerName: ownerName,
            minThreshold: minThreshold,
            registeredAt: uint64(block.timestamp),
            active: true
        });
        totalPolicies += 1;

        emit PolicyRegistered(policyHash, ownerName, minThreshold);
    }

    /// @notice Deactivate policy (e.g. owner revoked or audit failed).
    function deactivatePolicy(bytes32 policyHash) external onlyAdmin {
        require(policies[policyHash].active, "PolicyRegistry: not active");
        policies[policyHash].active = false;
        emit PolicyDeactivated(policyHash);
    }

    /// @notice Register a policy-service (off-chain verifier with a signing key).
    function registerService(bytes32 serviceId) external onlyAdmin {
        require(serviceId != bytes32(0), "PolicyRegistry: empty service");
        require(!policyServices[serviceId], "PolicyRegistry: service exists");
        policyServices[serviceId] = true;
        activeServiceCount += 1;
        emit ServiceRegistered(serviceId);
    }

    /// @notice Remove a policy-service (rotation).
    function removeService(bytes32 serviceId) external onlyAdmin {
        require(policyServices[serviceId], "PolicyRegistry: service not found");
        policyServices[serviceId] = false;
        activeServiceCount -= 1;
        emit ServiceRemoved(serviceId);
    }

    /// @notice Read helper: is policy active?
    function isActive(bytes32 policyHash) external view returns (bool) {
        return policies[policyHash].active;
    }

    /// @notice Read helper: get min threshold for a policy.
    function getThreshold(bytes32 policyHash) external view returns (uint8) {
        return policies[policyHash].minThreshold;
    }

    /// @notice Transfer admin role.
    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "PolicyRegistry: zero admin");
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }
}
