// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title MerkleProof
/// @notice Gas-efficient merkle proof verification
library MerkleProof {
    /// @notice Verify a merkle proof
    /// @param proof Array of sibling hashes from leaf to root
    /// @param root The expected merkle root
    /// @param leaf The leaf hash to verify
    /// @return True if the proof is valid
    function verify(
        bytes32[] calldata proof,
        bytes32 root,
        bytes32 leaf
    ) internal pure returns (bool) {
        bytes32 computedHash = leaf;

        for (uint256 i = 0; i < proof.length; i++) {
            computedHash = _hashPair(computedHash, proof[i]);
        }

        return computedHash == root;
    }

    /// @notice Hash a pair of nodes (sorted for consistency)
    function _hashPair(bytes32 a, bytes32 b) private pure returns (bytes32) {
        return a < b ? _efficientHash(a, b) : _efficientHash(b, a);
    }

    /// @notice Gas-efficient keccak256 for two bytes32 values
    function _efficientHash(bytes32 a, bytes32 b) private pure returns (bytes32 value) {
        assembly {
            mstore(0x00, a)
            mstore(0x20, b)
            value := keccak256(0x00, 0x40)
        }
    }
}
