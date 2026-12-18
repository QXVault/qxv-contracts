// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title Commitments — QXV commit-to-future registry
/// @notice Stores commitments with reveal epoch and enforces single-use reveal.
/// @dev Contract-level enforcement of invariant I2 (non-disclosure + single reveal).
///      On-chain checks are the first line of defense; zk-STARK is the second.
contract Commitments {
    struct CommitmentRecord {
        uint64 revealEpoch;
        bool used;
        uint64 createdAt;
        address committer;
    }

    address public admin;
    uint64 public currentEpoch;
    uint64 public maxRevealEpochLookahead;

    mapping(bytes32 => CommitmentRecord) public commitments;
    uint256 public totalCommitments;
    uint256 public totalRevealed;

    event CommitmentPublished(
        bytes32 indexed commitment,
        address indexed committer,
        uint64 revealEpoch,
        uint64 createdAt
    );
    event CommitmentUsed(bytes32 indexed commitment, uint64 epoch);
    event EpochAdvanced(uint64 oldEpoch, uint64 newEpoch);
    event AdminTransferred(address indexed oldAdmin, address indexed newAdmin);

    modifier onlyAdmin() {
        require(msg.sender == admin, "Commitments: not admin");
        _;
    }

    constructor() {
        admin = msg.sender;
        currentEpoch = 0;
        maxRevealEpochLookahead = 1000;
    }

    /// @notice Publish a commitment C = H(pubkey || policy_hash || expiry || nonce).
    /// @param commitment The commitment hash (bytes32).
    /// @param revealEpoch The epoch until which the commitment may be revealed.
    function publishCommitment(bytes32 commitment, uint64 revealEpoch) external {
        require(commitment != bytes32(0), "Commitments: empty commitment");
        require(revealEpoch > currentEpoch, "Commitments: revealEpoch in past");
        require(
            revealEpoch <= currentEpoch + maxRevealEpochLookahead,
            "Commitments: revealEpoch too far"
        );

        CommitmentRecord storage rec = commitments[commitment];
        require(!rec.used && rec.createdAt == 0, "Commitments: already exists");

        commitments[commitment] = CommitmentRecord({
            revealEpoch: revealEpoch,
            used: false,
            createdAt: uint64(block.timestamp),
            committer: msg.sender
        });
        totalCommitments += 1;

        emit CommitmentPublished(commitment, msg.sender, revealEpoch, uint64(block.timestamp));
    }

    /// @notice Mark a commitment as used (called by tx-verifier before signature check).
    /// @dev Enforces single-reveal: a commitment can be marked used only once.
    ///      The check `used == false` happens BEFORE any signature verification in
    ///      the transaction pipeline, which closes the double-reveal vector.
    function markUsed(bytes32 commitment) external onlyAdmin {
        CommitmentRecord storage rec = commitments[commitment];
        require(rec.createdAt != 0, "Commitments: not found");
        require(!rec.used, "Commitments: already used");
        require(currentEpoch <= rec.revealEpoch, "Commitments: reveal expired");

        rec.used = true;
        totalRevealed += 1;

        emit CommitmentUsed(commitment, currentEpoch);
    }

    /// @notice Advance current epoch. Only admin (pallet consensus).
    function advanceEpoch(uint64 newEpoch) external onlyAdmin {
        require(newEpoch > currentEpoch, "Commitments: must increase");
        emit EpochAdvanced(currentEpoch, newEpoch);
        currentEpoch = newEpoch;
    }

    /// @notice Read helper: is commitment still revealable?
    function isRevealable(bytes32 commitment) external view returns (bool) {
        CommitmentRecord storage rec = commitments[commitment];
        if (rec.createdAt == 0) return false;
        if (rec.used) return false;
        if (currentEpoch > rec.revealEpoch) return false;
        return true;
    }

    /// @notice Transfer admin role.
    function transferAdmin(address newAdmin) external onlyAdmin {
        require(newAdmin != address(0), "Commitments: zero admin");
        emit AdminTransferred(admin, newAdmin);
        admin = newAdmin;
    }

    /// @notice Update max lookahead. Only admin.
    function setMaxRevealEpochLookahead(uint64 newLookahead) external onlyAdmin {
        require(newLookahead > 0, "Commitments: zero lookahead");
        maxRevealEpochLookahead = newLookahead;
    }
}
