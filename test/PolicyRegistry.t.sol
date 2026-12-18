// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/PolicyRegistry.sol";

contract PolicyRegistryTest is Test {
    PolicyRegistry reg;

    bytes32 constant POLICY_A = keccak256("policy-a");
    bytes32 constant POLICY_B = keccak256("policy-b");
    bytes32 constant OWNER_ALEX = keccak256("alex");
    bytes32 constant OWNER_BOB = keccak256("bob");
    bytes32 constant SVC_1 = keccak256("svc-1");
    bytes32 constant SVC_2 = keccak256("svc-2");
    bytes32 constant SVC_3 = keccak256("svc-3");
    bytes32 constant SVC_4 = keccak256("svc-4");
    bytes32 constant SVC_5 = keccak256("svc-5");

    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    function setUp() public {
        reg = new PolicyRegistry();
        // register 5 services (quorum 3/5)
        reg.registerService(SVC_1);
        reg.registerService(SVC_2);
        reg.registerService(SVC_3);
        reg.registerService(SVC_4);
        reg.registerService(SVC_5);
    }

    function test_InitialState() public {
        assertEq(reg.admin(), address(this));
        assertEq(reg.activeServiceCount(), 5);
        assertEq(reg.totalPolicies(), 0);
    }

    function test_RegisterPolicy_Valid() public {
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        (bytes32 ownerName, uint8 minThreshold, uint64 registeredAt, bool active) = reg.policies(POLICY_A);
        assertEq(ownerName, OWNER_ALEX);
        assertEq(minThreshold, 3);
        assertGt(registeredAt, 0);
        assertTrue(active);
        assertEq(reg.totalPolicies(), 1);
    }

    function test_RegisterPolicy_RevertsIfEmptyHash() public {
        vm.expectRevert("PolicyRegistry: empty hash");
        reg.registerPolicy(bytes32(0), OWNER_ALEX, 3);
    }

    function test_RegisterPolicy_RevertsIfEmptyOwner() public {
        vm.expectRevert("PolicyRegistry: empty owner");
        reg.registerPolicy(POLICY_A, bytes32(0), 3);
    }

    function test_RegisterPolicy_RevertsIfThresholdLow() public {
        vm.expectRevert("PolicyRegistry: threshold too low");
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 0);
    }

    function test_RegisterPolicy_RevertsIfThresholdExceedsQuorum() public {
        vm.expectRevert("PolicyRegistry: threshold exceeds quorum");
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 6);
    }

    function test_RegisterPolicy_RevertsIfAlreadyActive() public {
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        vm.expectRevert("PolicyRegistry: already active");
        reg.registerPolicy(POLICY_A, OWNER_BOB, 3);
    }

    function test_RegisterPolicy_OnlyAdmin() public {
        vm.prank(bob);
        vm.expectRevert("PolicyRegistry: not admin");
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
    }

    function test_DeactivatePolicy_Valid() public {
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        reg.deactivatePolicy(POLICY_A);
        (,,, bool active) = reg.policies(POLICY_A);
        assertFalse(active);
        assertFalse(reg.isActive(POLICY_A));
    }

    function test_DeactivatePolicy_RevertsIfNotActive() public {
        vm.expectRevert("PolicyRegistry: not active");
        reg.deactivatePolicy(POLICY_A);
    }

    function test_DeactivatePolicy_OnlyAdmin() public {
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        vm.prank(bob);
        vm.expectRevert("PolicyRegistry: not admin");
        reg.deactivatePolicy(POLICY_A);
    }

    function test_RegisterService_Valid() public {
        // already registered 5 in setUp — count is 5
        assertEq(reg.activeServiceCount(), 5);
    }

    function test_RegisterService_RevertsIfExists() public {
        vm.expectRevert("PolicyRegistry: service exists");
        reg.registerService(SVC_1);
    }

    function test_RegisterService_RevertsIfEmpty() public {
        vm.expectRevert("PolicyRegistry: empty service");
        reg.registerService(bytes32(0));
    }

    function test_RegisterService_OnlyAdmin() public {
        vm.prank(bob);
        vm.expectRevert("PolicyRegistry: not admin");
        reg.registerService(keccak256("svc-6"));
    }

    function test_RemoveService_Valid() public {
        reg.removeService(SVC_1);
        assertEq(reg.activeServiceCount(), 4);
        assertFalse(reg.policyServices(SVC_1));
    }

    function test_RemoveService_RevertsIfNotFound() public {
        vm.expectRevert("PolicyRegistry: service not found");
        reg.removeService(keccak256("svc-unknown"));
    }

    function test_RemoveService_OnlyAdmin() public {
        vm.prank(bob);
        vm.expectRevert("PolicyRegistry: not admin");
        reg.removeService(SVC_1);
    }

    function test_GetThreshold() public {
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        assertEq(reg.getThreshold(POLICY_A), 3);
    }

    function test_MultiplePolicies() public {
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        reg.registerPolicy(POLICY_B, OWNER_BOB, 4);
        assertEq(reg.totalPolicies(), 2);
        assertEq(reg.getThreshold(POLICY_A), 3);
        assertEq(reg.getThreshold(POLICY_B), 4);
    }

    function test_TransferAdmin() public {
        reg.transferAdmin(bob);
        assertEq(reg.admin(), bob);
    }

    function test_TransferAdmin_RevertsIfNotAdmin() public {
        vm.prank(bob);
        vm.expectRevert("PolicyRegistry: not admin");
        reg.transferAdmin(bob);
    }

    function test_I4_ThresholdEnforcedAtRegistryLayer() public {
        // Scenario: register policy with threshold 3 of 5.
        // zkvm-policy checks quorum >= threshold. Contract registers threshold.
        reg.registerPolicy(POLICY_A, OWNER_ALEX, 3);
        assertEq(reg.getThreshold(POLICY_A), 3);
        assertTrue(reg.isActive(POLICY_A));
    }
}
