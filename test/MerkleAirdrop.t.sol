// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, console2} from "forge-std/Test.sol";
import {MerkleAirdrop} from "../src/MerkleAirdrop.sol";
import {MockERC20} from "./mocks/MockERC20.sol";

contract MerkleAirdropTest is Test {
    MerkleAirdrop public airdrop;
    MockERC20 public token;

    address public owner = address(this);
    address public alice = address(0xA11CE);
    address public bob = address(0xB0B);
    address public charlie = address(0xC4A7);

    uint256 public constant AIRDROP_AMOUNT = 1_000_000e18;
    uint256 public constant DURATION = 30 days;

    // Pre-computed merkle tree for testing:
    // Leaves (index, address, amount):
    // 0: alice, 100e18
    // 1: bob, 200e18
    // 2: charlie, 300e18
    bytes32 public merkleRoot;
    bytes32[] public aliceProof;
    bytes32[] public bobProof;
    bytes32[] public charlieProof;

    function setUp() public {
        token = new MockERC20("Test Token", "TEST", 18);
        
        // Build merkle tree
        bytes32 leaf0 = keccak256(bytes.concat(keccak256(abi.encode(0, alice, 100e18))));
        bytes32 leaf1 = keccak256(bytes.concat(keccak256(abi.encode(1, bob, 200e18))));
        bytes32 leaf2 = keccak256(bytes.concat(keccak256(abi.encode(2, charlie, 300e18))));
        
        // Hash pairs (sorted)
        bytes32 hash01 = _hashPair(leaf0, leaf1);
        bytes32 hash2 = leaf2; // Odd leaf gets promoted
        
        // Root
        merkleRoot = _hashPair(hash01, hash2);
        
        // Build proofs
        aliceProof = new bytes32[](2);
        aliceProof[0] = leaf1;
        aliceProof[1] = hash2;
        
        bobProof = new bytes32[](2);
        bobProof[0] = leaf0;
        bobProof[1] = hash2;
        
        charlieProof = new bytes32[](1);
        charlieProof[0] = hash01;

        airdrop = new MerkleAirdrop(address(token), merkleRoot, DURATION);
        
        // Fund the airdrop
        token.mint(address(airdrop), AIRDROP_AMOUNT);
    }

    function _hashPair(bytes32 a, bytes32 b) internal pure returns (bytes32) {
        return a < b ? keccak256(abi.encodePacked(a, b)) : keccak256(abi.encodePacked(b, a));
    }

    /*//////////////////////////////////////////////////////////////
                              CLAIM TESTS
    //////////////////////////////////////////////////////////////*/

    function test_Claim_Alice() public {
        vm.prank(alice);
        airdrop.claim(0, 100e18, aliceProof);

        assertEq(token.balanceOf(alice), 100e18);
        assertTrue(airdrop.isClaimed(0));
    }

    function test_Claim_Bob() public {
        vm.prank(bob);
        airdrop.claim(1, 200e18, bobProof);

        assertEq(token.balanceOf(bob), 200e18);
        assertTrue(airdrop.isClaimed(1));
    }

    function test_Claim_Charlie() public {
        vm.prank(charlie);
        airdrop.claim(2, 300e18, charlieProof);

        assertEq(token.balanceOf(charlie), 300e18);
        assertTrue(airdrop.isClaimed(2));
    }

    function test_Claim_AllThree() public {
        vm.prank(alice);
        airdrop.claim(0, 100e18, aliceProof);

        vm.prank(bob);
        airdrop.claim(1, 200e18, bobProof);

        vm.prank(charlie);
        airdrop.claim(2, 300e18, charlieProof);

        assertEq(token.balanceOf(alice), 100e18);
        assertEq(token.balanceOf(bob), 200e18);
        assertEq(token.balanceOf(charlie), 300e18);
    }

    function test_RevertIf_AlreadyClaimed() public {
        vm.startPrank(alice);
        airdrop.claim(0, 100e18, aliceProof);

        vm.expectRevert(MerkleAirdrop.AlreadyClaimed.selector);
        airdrop.claim(0, 100e18, aliceProof);
        vm.stopPrank();
    }

    function test_RevertIf_InvalidProof_WrongAmount() public {
        vm.prank(alice);
        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(0, 999e18, aliceProof); // Wrong amount
    }

    function test_RevertIf_InvalidProof_WrongAddress() public {
        vm.prank(bob); // Bob tries to use Alice's proof
        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(0, 100e18, aliceProof);
    }

    function test_RevertIf_InvalidProof_WrongIndex() public {
        vm.prank(alice);
        vm.expectRevert(MerkleAirdrop.InvalidProof.selector);
        airdrop.claim(1, 100e18, aliceProof); // Wrong index
    }

    function test_RevertIf_AirdropExpired() public {
        vm.warp(block.timestamp + DURATION + 1);

        vm.prank(alice);
        vm.expectRevert(MerkleAirdrop.AirdropExpired.selector);
        airdrop.claim(0, 100e18, aliceProof);
    }

    /*//////////////////////////////////////////////////////////////
                           OWNER FUNCTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_SetMerkleRoot() public {
        bytes32 newRoot = keccak256("new root");
        airdrop.setMerkleRoot(newRoot);
        assertEq(airdrop.merkleRoot(), newRoot);
    }

    function test_RevertIf_SetMerkleRoot_NotOwner() public {
        vm.prank(alice);
        vm.expectRevert(MerkleAirdrop.NotOwner.selector);
        airdrop.setMerkleRoot(keccak256("new root"));
    }

    function test_Sweep() public {
        vm.warp(block.timestamp + DURATION + 1);
        
        uint256 balance = token.balanceOf(address(airdrop));
        airdrop.sweep(owner);
        
        assertEq(token.balanceOf(owner), balance);
        assertEq(token.balanceOf(address(airdrop)), 0);
    }

    function test_RevertIf_Sweep_NotExpired() public {
        vm.expectRevert(MerkleAirdrop.AirdropNotExpired.selector);
        airdrop.sweep(owner);
    }

    function test_RevertIf_Sweep_NotOwner() public {
        vm.warp(block.timestamp + DURATION + 1);
        
        vm.prank(alice);
        vm.expectRevert(MerkleAirdrop.NotOwner.selector);
        airdrop.sweep(alice);
    }

    function test_SweepToken_OtherToken() public {
        MockERC20 otherToken = new MockERC20("Other", "OTH", 18);
        otherToken.mint(address(airdrop), 1000e18);

        // Can sweep other tokens anytime
        airdrop.sweepToken(address(otherToken), owner);
        assertEq(otherToken.balanceOf(owner), 1000e18);
    }

    function test_RevertIf_SweepToken_AirdropToken_NotExpired() public {
        vm.expectRevert(MerkleAirdrop.AirdropNotExpired.selector);
        airdrop.sweepToken(address(token), owner);
    }

    /*//////////////////////////////////////////////////////////////
                              VIEW FUNCTION TESTS
    //////////////////////////////////////////////////////////////*/

    function test_IsClaimed_False() public view {
        assertFalse(airdrop.isClaimed(0));
        assertFalse(airdrop.isClaimed(1));
        assertFalse(airdrop.isClaimed(255));
        assertFalse(airdrop.isClaimed(256));
    }

    function test_IsClaimed_True_AfterClaim() public {
        vm.prank(alice);
        airdrop.claim(0, 100e18, aliceProof);

        assertTrue(airdrop.isClaimed(0));
        assertFalse(airdrop.isClaimed(1)); // Others unaffected
    }

    /*//////////////////////////////////////////////////////////////
                              BITMAP TESTS
    //////////////////////////////////////////////////////////////*/

    function test_BitmapBoundary_Index255() public {
        // Test edge of first word
        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(255, alice, 100e18))));
        bytes32 newRoot = leaf; // Single leaf tree
        
        MerkleAirdrop newAirdrop = new MerkleAirdrop(address(token), newRoot, DURATION);
        token.mint(address(newAirdrop), 100e18);

        vm.prank(alice);
        newAirdrop.claim(255, 100e18, new bytes32[](0));

        assertTrue(newAirdrop.isClaimed(255));
        assertFalse(newAirdrop.isClaimed(254));
        assertFalse(newAirdrop.isClaimed(256));
    }

    function test_BitmapBoundary_Index256() public {
        // Test start of second word
        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(256, alice, 100e18))));
        bytes32 newRoot = leaf;
        
        MerkleAirdrop newAirdrop = new MerkleAirdrop(address(token), newRoot, DURATION);
        token.mint(address(newAirdrop), 100e18);

        vm.prank(alice);
        newAirdrop.claim(256, 100e18, new bytes32[](0));

        assertTrue(newAirdrop.isClaimed(256));
        assertFalse(newAirdrop.isClaimed(255));
        assertFalse(newAirdrop.isClaimed(257));
    }

    /*//////////////////////////////////////////////////////////////
                              FUZZ TESTS
    //////////////////////////////////////////////////////////////*/

    function testFuzz_IsClaimed_Bitmap(uint256 index) public {
        // All should start unclaimed
        assertFalse(airdrop.isClaimed(index));
    }
}
