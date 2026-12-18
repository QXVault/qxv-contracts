// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/QC721.sol";

contract QC721Test is Test {
    QC721 nft;
    address creator = address(0xC4EA);
    address bob = address(0xB0B);
    address carol = address(0xCA401);

    bytes32 constant PROOF1 = keccak256("mint");
    bytes32 constant PROOF2 = keccak256("transfer1");
    bytes32 constant PROOF3 = keccak256("transfer2");

    function setUp() public {
        nft = new QC721("QXV NFT", "QXVNFT");
    }

    function test_Mint() public {
        nft.mint(1, PROOF1, 500);
        assertEq(nft.ownerOf(1), address(this));
        assertEq(nft.balanceOf(address(this)), 1);
        assertTrue(nft.exists(1));
        assertEq(nft.royaltyBps(1), 500);
        assertEq(nft.provenanceCount(1), 1);
    }

    function test_Mint_RevertsIfAlreadyMinted() public {
        nft.mint(1, PROOF1, 500);
        vm.expectRevert("QC721: already minted");
        nft.mint(1, PROOF1, 500);
    }

    function test_Mint_RevertsIfRoyaltyTooHigh() public {
        vm.expectRevert("QC721: royalty too high");
        nft.mint(1, PROOF1, 2000);
    }

    function test_Transfer_NotOwnerReverts() public {
        nft.mint(1, PROOF1, 500);
        vm.prank(bob);
        vm.expectRevert("QC721: not owner or approved");
        nft.transfer(1, carol, PROOF2);
    }

    function test_Transfer_WithRoyalty() public {
        // creator mints
        vm.prank(creator);
        nft.mint(1, PROOF1, 1000); // 10%

        // creator transfers to bob, paying 1 ether
        vm.deal(creator, 10 ether);
        vm.prank(creator);
        nft.transfer{value: 1 ether}(1, bob, PROOF2);

        // royalty should be 0.1 ether paid to creator (original creator = creator)
        // but creator is also sender so gets royalty back + remainder
        // check: bob is new owner, provenance count is 2
        assertEq(nft.ownerOf(1), bob);
        assertEq(nft.provenanceCount(1), 2);
    }

    function test_Transfer_RoyaltyToOriginalCreator() public {
        // creator mints
        vm.prank(creator);
        nft.mint(1, PROOF1, 1000); // 10%

        // creator transfers to bob (free, no value)
        vm.prank(creator);
        nft.transfer(1, bob, PROOF2);

        // bob transfers to carol, paying 1 ether
        vm.deal(bob, 10 ether);
        uint256 creatorBefore = creator.balance;
        vm.prank(bob);
        nft.transfer{value: 1 ether}(1, carol, PROOF3);

        // 10% of 1 ether = 0.1 ether to creator
        assertEq(creator.balance - creatorBefore, 0.1 ether);
        assertEq(nft.ownerOf(1), carol);
        assertEq(nft.provenanceCount(1), 3);
    }

    function test_Transfer_ApprovedCanTransfer() public {
        nft.mint(1, PROOF1, 500);
        nft.approve(bob, 1);
        vm.prank(bob);
        nft.transfer(1, carol, PROOF2);
        assertEq(nft.ownerOf(1), carol);
    }

    function test_Transfer_RevertsIfNotMinted() public {
        vm.expectRevert("QC721: not minted");
        nft.transfer(1, bob, PROOF2);
    }
}
