// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/Commitments.sol";

contract CommitmentsTest is Test {
    Commitments c;
    bytes32 constant CM = keccak256("commitment-1");
    bytes32 constant CM2 = keccak256("commitment-2");
    bytes32 constant CM3 = keccak256("commitment-3");

    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    function setUp() public {
        c = new Commitments();
        c.advanceEpoch(10);
    }

    function test_InitialState() public {
        assertEq(c.admin(), address(this));
        assertEq(c.currentEpoch(), 10);
        assertEq(c.totalCommitments(), 0);
        assertEq(c.totalRevealed(), 0);
    }

    function test_PublishCommitment_Valid() public {
        c.publishCommitment(CM, 100);
        (uint64 revealEpoch, bool used, uint64 createdAt, address committer) = c.commitments(CM);
        assertEq(revealEpoch, 100);
        assertFalse(used);
        assertGt(createdAt, 0);
        assertEq(committer, address(this));
        assertEq(c.totalCommitments(), 1);
    }

    function test_PublishCommitment_RevertsIfEmpty() public {
        vm.expectRevert("Commitments: empty commitment");
        c.publishCommitment(bytes32(0), 100);
    }

    function test_PublishCommitment_RevertsIfPast() public {
        vm.expectRevert("Commitments: revealEpoch in past");
        c.publishCommitment(CM, 5);
    }

    function test_PublishCommitment_RevertsIfTooFar() public {
        vm.expectRevert("Commitments: revealEpoch too far");
        c.publishCommitment(CM, 2000);
    }

    function test_PublishCommitment_RevertsIfExists() public {
        c.publishCommitment(CM, 100);
        vm.expectRevert("Commitments: already exists");
        c.publishCommitment(CM, 200);
    }

    function test_MarkUsed_Valid() public {
        c.publishCommitment(CM, 100);
        c.markUsed(CM);

        (, bool used,,) = c.commitments(CM);
        assertTrue(used);
        assertEq(c.totalRevealed(), 1);
    }

    function test_MarkUsed_RevertsIfNotFound() public {
        vm.expectRevert("Commitments: not found");
        c.markUsed(CM2);
    }

    function test_MarkUsed_RevertsIfAlreadyUsed() public {
        c.publishCommitment(CM, 100);
        c.markUsed(CM);
        vm.expectRevert("Commitments: already used");
        c.markUsed(CM);
    }

    function test_MarkUsed_RevertsIfExpired() public {
        c.publishCommitment(CM, 15);
        c.advanceEpoch(20);
        vm.expectRevert("Commitments: reveal expired");
        c.markUsed(CM);
    }

    function test_MarkUsed_OnlyAdmin() public {
        c.publishCommitment(CM, 100);
        vm.prank(bob);
        vm.expectRevert("Commitments: not admin");
        c.markUsed(CM);
    }

    function test_AdvanceEpoch_Valid() public {
        c.advanceEpoch(50);
        assertEq(c.currentEpoch(), 50);
    }

    function test_AdvanceEpoch_RevertsIfNotIncreasing() public {
        vm.expectRevert("Commitments: must increase");
        c.advanceEpoch(5);
    }

    function test_AdvanceEpoch_OnlyAdmin() public {
        vm.prank(bob);
        vm.expectRevert("Commitments: not admin");
        c.advanceEpoch(100);
    }

    function test_IsRevealable_True() public {
        c.publishCommitment(CM, 100);
        assertTrue(c.isRevealable(CM));
    }

    function test_IsRevealable_FalseIfNotFound() public {
        assertFalse(c.isRevealable(CM2));
    }

    function test_IsRevealable_FalseIfUsed() public {
        c.publishCommitment(CM, 100);
        c.markUsed(CM);
        assertFalse(c.isRevealable(CM));
    }

    function test_IsRevealable_FalseIfExpired() public {
        c.publishCommitment(CM, 15);
        c.advanceEpoch(20);
        assertFalse(c.isRevealable(CM));
    }

    function test_MultipleCommitments() public {
        c.publishCommitment(CM, 100);
        c.publishCommitment(CM2, 200);
        c.publishCommitment(CM3, 300);

        c.markUsed(CM);
        c.markUsed(CM2);

        assertEq(c.totalCommitments(), 3);
        assertEq(c.totalRevealed(), 2);
        assertFalse(c.isRevealable(CM));
        assertFalse(c.isRevealable(CM2));
        assertTrue(c.isRevealable(CM3));
    }

    function test_TransferAdmin() public {
        c.transferAdmin(bob);
        assertEq(c.admin(), bob);
    }

    function test_TransferAdmin_RevertsIfNotAdmin() public {
        vm.prank(bob);
        vm.expectRevert("Commitments: not admin");
        c.transferAdmin(bob);
    }

    function test_SetMaxLookahead() public {
        c.setMaxRevealEpochLookahead(500);
        assertEq(c.maxRevealEpochLookahead(), 500);
    }

    function test_SetMaxLookahead_RevertsIfZero() public {
        vm.expectRevert("Commitments: zero lookahead");
        c.setMaxRevealEpochLookahead(0);
    }

    function test_DoubleRevealBlockedAtContractLayer() public {
        // Scenario: attacker tries to reveal the same commitment twice.
        // Contract rejects the second attempt regardless of signature validity.
        c.publishCommitment(CM, 100);
        c.markUsed(CM);
        vm.expectRevert("Commitments: already used");
        c.markUsed(CM);
    }
}
