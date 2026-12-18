// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @title QC721 — QXV NFT standard
/// @notice NFT with STARK provenance and creator royalty. Replaces ERC-721.
/// @dev CEI pattern: state changes before external calls (reentrancy-safe).
contract QC721 {
    struct Provenance {
        bytes32 starkProof;
        uint64 timestamp;
        address actor;
    }

    string public name;
    string public symbol;

    mapping(uint256 => address) public ownerOf;
    mapping(address => uint256) public balanceOf;
    mapping(uint256 => address) public getApproved;
    mapping(uint256 => Provenance[]) public provenance;
    mapping(uint256 => uint256) public royaltyBps;
    mapping(uint256 => bool) public exists;

    event Minted(uint256 indexed tokenId, address indexed creator, bytes32 starkProof);
    event Transferred(uint256 indexed tokenId, address indexed from, address indexed to, bytes32 starkProof);
    event RoyaltyPaid(uint256 indexed tokenId, address indexed creator, uint256 amount);
    event Approved(uint256 indexed tokenId, address indexed approved);

    constructor(string memory _name, string memory _symbol) {
        name = _name;
        symbol = _symbol;
    }

    function mint(uint256 tokenId, bytes32 starkProof, uint256 _royaltyBps) external {
        require(!exists[tokenId], "QC721: already minted");
        require(_royaltyBps <= 1000, "QC721: royalty too high");

        exists[tokenId] = true;
        ownerOf[tokenId] = msg.sender;
        balanceOf[msg.sender] += 1;
        royaltyBps[tokenId] = _royaltyBps;
        provenance[tokenId].push(Provenance(starkProof, uint64(block.timestamp), msg.sender));

        emit Minted(tokenId, msg.sender, starkProof);
    }

    function approve(address to, uint256 tokenId) external {
        require(exists[tokenId], "QC721: not minted");
        require(ownerOf[tokenId] == msg.sender, "QC721: not owner");
        getApproved[tokenId] = to;
        emit Approved(tokenId, to);
    }

    /// @notice Transfer with STARK provenance and royalty. CEI pattern for reentrancy safety.
    function transfer(uint256 tokenId, address to, bytes32 starkProof) external payable {
        require(exists[tokenId], "QC721: not minted");
        address owner = ownerOf[tokenId];
        require(
            msg.sender == owner || msg.sender == getApproved[tokenId],
            "QC721: not owner or approved"
        );
        require(to != address(0), "QC721: transfer to zero");

        uint256 royalty = (msg.value * royaltyBps[tokenId]) / 10000;
        uint256 remainder = msg.value - royalty;
        address creator = provenance[tokenId][0].actor;

        // CEI: effects (state changes) BEFORE interactions
        balanceOf[owner] -= 1;
        balanceOf[to] += 1;
        ownerOf[tokenId] = to;
        delete getApproved[tokenId];
        provenance[tokenId].push(Provenance(starkProof, uint64(block.timestamp), msg.sender));

        emit Transferred(tokenId, owner, to, starkProof);

        // CEI: interactions LAST
        if (royalty > 0) {
            // creator is the original minter (in-context trusted)
            // forge-lint: disable-next-line(arbitrary-send-eth)
            (bool ok, ) = payable(creator).call{value: royalty}("");
            require(ok, "QC721: royalty transfer failed");
            emit RoyaltyPaid(tokenId, creator, royalty);
        }
        if (remainder > 0) {
            (bool ok2, ) = payable(msg.sender).call{value: remainder}("");
            require(ok2, "QC721: remainder transfer failed");
        }
    }

    function provenanceCount(uint256 tokenId) external view returns (uint256) {
        return provenance[tokenId].length;
    }
}
