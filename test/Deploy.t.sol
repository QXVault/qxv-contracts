// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../script/Deploy.s.sol";
import "../src/QC20.sol";
import "../src/QC721.sol";
import "../src/wQXV.sol";
import "../src/NameRegistry.sol";
import "../src/Commitments.sol";
import "../src/PolicyRegistry.sol";
import "../src/P2PEscrow.sol";
import "../src/OfframpEscrow.sol";

contract DeployTest is Test {
    DeployScript deployer;
    DeployScript.Deployment d;

    address admin = address(0xAD);
    address bridge = address(0xB41D63);
    address treasury = address(0x77EA5);
    uint256 initialSupply = 1_000_000_000_000e18;

    function setUp() public {
        deployer = new DeployScript();
        vm.setEnv("ADMIN", vm.toString(admin));
        vm.setEnv("BRIDGE", vm.toString(bridge));
        vm.setEnv("FEE_TREASURY", vm.toString(treasury));
        vm.setEnv("INITIAL_SUPPLY", vm.toString(initialSupply));
        d = deployer.deploy();
    }

    // ---- deploy basics ----

    function test_Deploy_AllContractsNonZero() public view {
        assertTrue(d.qc20 != address(0));
        assertTrue(d.qc721 != address(0));
        assertTrue(d.wqxv != address(0));
        assertTrue(d.nameRegistry != address(0));
        assertTrue(d.commitments != address(0));
        assertTrue(d.policyRegistry != address(0));
        assertTrue(d.p2pEscrow != address(0));
        assertTrue(d.offrampEscrow != address(0));
    }

    function test_Deploy_AdminAndTreasuryRecorded() public view {
        assertEq(d.admin, admin);
        assertEq(d.feeTreasury, treasury);
    }

    // ---- QC20 bootstrap ----

    function test_Deploy_AdminGetsFullSupply() public view {
        assertEq(QC20(d.qc20).balanceOf(admin), initialSupply);
        assertEq(QC20(d.qc20).totalSupply(), initialSupply);
    }

    function test_Deploy_DeployerHasZeroBalance() public view {
        assertEq(QC20(d.qc20).balanceOf(address(deployer)), 0);
    }

    function test_Deploy_DeployerRemovedFromWhitelist() public view {
        assertFalse(QC20(d.qc20).escrowWhitelist(address(deployer)));
    }

    function test_Deploy_P2PEscrowWhitelisted() public view {
        assertTrue(QC20(d.qc20).escrowWhitelist(d.p2pEscrow));
    }

    function test_Deploy_OfframpEscrowWhitelisted() public view {
        assertTrue(QC20(d.qc20).escrowWhitelist(d.offrampEscrow));
    }

    // ---- PolicyRegistry ----

    function test_Deploy_FiveServicesRegistered() public view {
        assertEq(PolicyRegistry(d.policyRegistry).activeServiceCount(), 5);
    }

    function test_Deploy_ServicesMatchExpectedIds() public view {
        PolicyRegistry pr = PolicyRegistry(d.policyRegistry);
        for (uint256 i = 0; i < 5; i++) {
            bytes32 svcId = keccak256(abi.encodePacked("policy-service-", i));
            assertTrue(pr.policyServices(svcId), "service not registered");
        }
    }

    // ---- Admin transfer ----

    function test_Deploy_AdminOnQC20() public view {
        assertEq(QC20(d.qc20).admin(), admin);
    }

    function test_Deploy_AdminOnNameRegistry() public view {
        assertEq(NameRegistry(d.nameRegistry).admin(), admin);
    }

    function test_Deploy_AdminOnCommitments() public view {
        assertEq(Commitments(d.commitments).admin(), admin);
    }

    function test_Deploy_AdminOnPolicyRegistry() public view {
        assertEq(PolicyRegistry(d.policyRegistry).admin(), admin);
    }

    function test_Deploy_AdminOnP2PEscrow() public view {
        assertEq(P2PEscrow(payable(d.p2pEscrow)).admin(), admin);
    }

    function test_Deploy_AdminOnOfframpEscrow() public view {
        assertEq(OfframpEscrow(d.offrampEscrow).admin(), admin);
    }

    // ---- Wiring ----

    function test_Deploy_WqxvBridgeCorrect() public view {
        assertEq(wQXV(d.wqxv).bridge(), bridge);
    }

    function test_Deploy_P2PEscrowTreasuryCorrect() public view {
        assertEq(P2PEscrow(payable(d.p2pEscrow)).feeTreasury(), treasury);
    }

    function test_Deploy_P2PEscrowFeeBps() public view {
        assertEq(P2PEscrow(payable(d.p2pEscrow)).feeBps(), 50);
    }

    function test_Deploy_OfframpEscrowUsesQC20() public view {
        assertEq(OfframpEscrow(d.offrampEscrow).qxvTokenDefault(), d.qc20);
    }

    // ---- Admin can work after transfer ----

    function test_Deploy_AdminCanRegisterPolicy() public {
        bytes32 policyHash = keccak256("policy-1");
        bytes32 ownerName = keccak256("alex");
        vm.prank(admin);
        PolicyRegistry(d.policyRegistry).registerPolicy(policyHash, ownerName, 3);
        assertTrue(PolicyRegistry(d.policyRegistry).isActive(policyHash));
        assertEq(PolicyRegistry(d.policyRegistry).getThreshold(policyHash), 3);
    }

    function test_Deploy_DeployerCannotRegisterPolicy() public {
        bytes32 policyHash = keccak256("policy-1");
        bytes32 ownerName = keccak256("alex");
        vm.expectRevert("PolicyRegistry: not admin");
        PolicyRegistry(d.policyRegistry).registerPolicy(policyHash, ownerName, 3);
    }

    function test_Deploy_AdminCanTransferBack() public {
        vm.prank(admin);
        QC20(d.qc20).transferAdmin(address(deployer));
        assertEq(QC20(d.qc20).admin(), address(deployer));
    }

    // ---- Validation ----

    function test_Deploy_RevertsIfZeroAdmin() public {
        vm.setEnv("ADMIN", vm.toString(address(0)));
        vm.expectRevert("Deploy: zero admin");
        deployer.deploy();
    }

    function test_Deploy_RevertsIfZeroBridge() public {
        vm.setEnv("ADMIN", vm.toString(admin));
        vm.setEnv("BRIDGE", vm.toString(address(0)));
        vm.expectRevert("Deploy: zero bridge");
        deployer.deploy();
    }

    function test_Deploy_RevertsIfZeroTreasury() public {
        vm.setEnv("ADMIN", vm.toString(admin));
        vm.setEnv("BRIDGE", vm.toString(bridge));
        vm.setEnv("FEE_TREASURY", vm.toString(address(0)));
        vm.expectRevert("Deploy: zero treasury");
        deployer.deploy();
    }
}
