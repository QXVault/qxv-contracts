// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/NameRegistry.sol";

contract NameRegistryTest is Test {
    NameRegistry reg;

    address alice = address(0xA11CE);
    address bob = address(0xB0B);

    bytes32 constant NAME_ALEX = keccak256("alex");
    bytes32 constant NAME_BOB = keccak256("bob");
    bytes32 constant PHONE_ALEX = keccak256("+79990001122");
    bytes32 constant PHONE_BOB = keccak256("+79990003344");
    bytes32 constant LEAF_ALEX = keccak256("pubkey-alex");
    bytes32 constant LEAF_BOB = keccak256("pubkey-bob");
    bytes32 constant CHAIN_ETH = keccak256("ethereum");
    bytes32 constant CHAIN_BTC = keccak256("bitcoin");
    bytes32 constant CHAIN_QXV = keccak256("qxv");
    bytes32 constant ADDR_ETH = keccak256("addr-eth-alex");
    bytes32 constant ADDR_BTC = keccak256("addr-btc-alex");
    bytes32 constant ADDR_QXV = keccak256("addr-qxv-alex");

    function setUp() public {
        reg = new NameRegistry();
    }

    function test_AdminIsDeployer() public {
        assertEq(reg.admin(), address(this));
    }

    function test_RegisterName_Valid() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);
        (
            address owner,
            bytes32 phoneHash,
            bytes32 merkleLeaf,
            uint64 registeredAt,
            bool phoneVerified,
            bool active
        ) = reg.names(NAME_ALEX);

        assertEq(owner, address(this));
        assertEq(phoneHash, PHONE_ALEX);
        assertEq(merkleLeaf, LEAF_ALEX);
        assertGt(registeredAt, 0);
        assertFalse(phoneVerified);
        assertTrue(active);
        assertEq(reg.phoneToName(PHONE_ALEX), NAME_ALEX);
    }

    function test_RegisterName_RevertsIfTaken() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);
        vm.expectRevert("NameRegistry: name taken");
        reg.registerName(NAME_ALEX, keccak256("other"), LEAF_BOB);
    }

    function test_RegisterName_RevertsIfPhoneTaken() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);
        vm.expectRevert("NameRegistry: phone taken");
        reg.registerName(NAME_BOB, PHONE_ALEX, LEAF_BOB);
    }

    function test_RegisterName_RevertsIfEmptyParams() public {
        vm.expectRevert("NameRegistry: empty name");
        reg.registerName(bytes32(0), PHONE_ALEX, LEAF_ALEX);
    }

    function test_UpdateAddresses_Valid() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);

        bytes32[] memory chains = new bytes32[](3);
        chains[0] = CHAIN_ETH;
        chains[1] = CHAIN_BTC;
        chains[2] = CHAIN_QXV;

        bytes32[] memory addrs = new bytes32[](3);
        addrs[0] = ADDR_ETH;
        addrs[1] = ADDR_BTC;
        addrs[2] = ADDR_QXV;

        reg.updateAddresses(NAME_ALEX, chains, addrs);

        assertEq(reg.getAddress(NAME_ALEX, CHAIN_ETH), ADDR_ETH);
        assertEq(reg.getAddress(NAME_ALEX, CHAIN_BTC), ADDR_BTC);
        assertEq(reg.getAddress(NAME_ALEX, CHAIN_QXV), ADDR_QXV);
    }

    function test_UpdateAddresses_RevertsIfNotOwner() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);

        bytes32[] memory chains = new bytes32[](1);
        chains[0] = CHAIN_ETH;
        bytes32[] memory addrs = new bytes32[](1);
        addrs[0] = ADDR_ETH;

        vm.prank(bob);
        vm.expectRevert("NameRegistry: not owner");
        reg.updateAddresses(NAME_ALEX, chains, addrs);
    }

    function test_UpdateAddresses_RevertsIfLengthMismatch() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);
        bytes32[] memory chains = new bytes32[](2);
        bytes32[] memory addrs = new bytes32[](1);
        vm.expectRevert("NameRegistry: length mismatch");
        reg.updateAddresses(NAME_ALEX, chains, addrs);
    }

    function test_VerifyPhone_Valid() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);
        reg.verifyPhone(NAME_ALEX);

        (,,, , bool phoneVerified,) = reg.names(NAME_ALEX);
        assertTrue(phoneVerified);
    }

    function test_VerifyPhone_RevertsIfNotOwner() public {
        reg.registerName(NAME_ALEX, PHONE_ALEX, LEAF_ALEX);
        vm.prank(bob);
        vm.expectRevert("NameRegistry: not owner");
        reg.verifyPhone(NAME_ALEX);
    }

    function test_SetMerkleRoot_Admin() public {
        bytes32 root = keccak256("merkle-root-1");
        reg.setMerkleRoot(root);
        assertEq(reg.merkleRoot(), root);
    }

    function test_SetMerkleRoot_RevertsIfNotAdmin() public {
        vm.prank(bob);
        vm.expectRevert("NameRegistry: not admin");
        reg.setMerkleRoot(keccak256("root"));
    }

    function test_SetMerkleRoot_RevertsIfEmpty() public {
        vm.expectRevert("NameRegistry: empty root");
        reg.setMerkleRoot(bytes32(0));
    }

    function test_TransferAdmin() public {
        vm.prank(address(0xBEEF));
        vm.expectRevert("NameRegistry: not admin");
        reg.transferAdmin(address(0xBEEF));

        reg.transferAdmin(bob);
        assertEq(reg.admin(), bob);
    }
}
