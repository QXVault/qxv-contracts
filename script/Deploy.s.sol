// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Script.sol";
import "forge-std/console.sol";
import "../src/QC20.sol";
import "../src/QC721.sol";
import "../src/wQXV.sol";
import "../src/NameRegistry.sol";
import "../src/Commitments.sol";
import "../src/PolicyRegistry.sol";
import "../src/P2PEscrow.sol";
import "../src/OfframpEscrow.sol";

/// @title DeployScript — deploys and wires the entire QXV contract system
/// @dev Uses deployCode cheatcode (bytecode loaded at runtime) to stay under EIP-170 size limit.
contract DeployScript is Script {
    struct Deployment {
        address qc20;
        address qc721;
        address wqxv;
        address nameRegistry;
        address commitments;
        address policyRegistry;
        address p2pEscrow;
        address offrampEscrow;
        address admin;
        address feeTreasury;
    }

    /// @notice Deploy + wire, without broadcast. Use for tests and dry-runs.
    function deploy() public returns (Deployment memory) {
        address admin = vm.envOr("ADMIN", msg.sender);
        address bridge = vm.envOr("BRIDGE", msg.sender);
        address treasury = vm.envOr("FEE_TREASURY", msg.sender);
        uint256 initialSupply = vm.envOr("INITIAL_SUPPLY", uint256(1_000_000_000_000e18));
        return _deploy(admin, bridge, treasury, initialSupply);
    }

    /// @notice Forge script entrypoint: deploy + broadcast + logs.
    function run() external returns (Deployment memory) {
        vm.startBroadcast();
        Deployment memory d = deploy();
        vm.stopBroadcast();
        _log(d);
        return d;
    }

    function _deploy(
        address admin,
        address bridge,
        address treasury,
        uint256 initialSupply
    ) internal returns (Deployment memory d) {
        require(admin != address(0), "Deploy: zero admin");
        require(bridge != address(0), "Deploy: zero bridge");
        require(treasury != address(0), "Deploy: zero treasury");
        require(initialSupply > 0, "Deploy: zero supply");

        d.admin = admin;
        d.feeTreasury = treasury;

        d.qc20 = deployCode("QC20.sol:QC20", abi.encode("QXV", "QXV", initialSupply));
        d.qc721 = deployCode("QC721.sol:QC721", abi.encode("QXV NFT", "QXVNFT"));
        d.wqxv = deployCode("wQXV.sol:wQXV", abi.encode(bridge));
        d.nameRegistry = deployCode("NameRegistry.sol:NameRegistry", abi.encode());
        d.commitments = deployCode("Commitments.sol:Commitments", abi.encode());
        d.policyRegistry = deployCode("PolicyRegistry.sol:PolicyRegistry", abi.encode());
        d.p2pEscrow = deployCode("P2PEscrow.sol:P2PEscrow", abi.encode(treasury, 50));
        d.offrampEscrow = deployCode("OfframpEscrow.sol:OfframpEscrow", abi.encode(d.qc20));

        QC20 qc20 = QC20(d.qc20);
        qc20.setEscrow(address(this), true);
        qc20.escrowTransfer(admin, initialSupply);
        qc20.setEscrow(address(this), false);
        qc20.setEscrow(d.p2pEscrow, true);
        qc20.setEscrow(d.offrampEscrow, true);

        PolicyRegistry pr = PolicyRegistry(d.policyRegistry);
        for (uint256 i = 0; i < 5; i++) {
            bytes32 svcId = keccak256(abi.encodePacked("policy-service-", i));
            pr.registerService(svcId);
        }

        if (admin != address(this)) {
            qc20.transferAdmin(admin);
            NameRegistry(d.nameRegistry).transferAdmin(admin);
            Commitments(d.commitments).transferAdmin(admin);
            pr.transferAdmin(admin);
            P2PEscrow(d.p2pEscrow).transferAdmin(admin);
            OfframpEscrow(d.offrampEscrow).transferAdmin(admin);
        }

        return d;
    }

    function _log(Deployment memory d) internal {
        console.log("=== QXV Deployment Complete ===");
        console.log("QC20:           ", d.qc20);
        console.log("QC721:          ", d.qc721);
        console.log("wQXV:           ", d.wqxv);
        console.log("NameRegistry:   ", d.nameRegistry);
        console.log("Commitments:    ", d.commitments);
        console.log("PolicyRegistry: ", d.policyRegistry);
        console.log("P2PEscrow:      ", d.p2pEscrow);
        console.log("OfframpEscrow:  ", d.offrampEscrow);
        console.log("Admin:          ", d.admin);
        console.log("FeeTreasury:    ", d.feeTreasury);
    }
}
