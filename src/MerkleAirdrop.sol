// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {IERC20} from "forge-std/interfaces/IERC20.sol";
import {MerkleProof} from "./lib/MerkleProof.sol";

/// @title MerkleAirdrop
/// @author Dragon Bot Z
/// @notice Gas-efficient merkle tree-based airdrop for ERC20 tokens
/// @dev Claimants prove their allocation using merkle proofs
contract MerkleAirdrop {
    /*//////////////////////////////////////////////////////////////
                                 ERRORS
    //////////////////////////////////////////////////////////////*/

    error AlreadyClaimed();
    error InvalidProof();
    error NotOwner();
    error AirdropExpired();
    error AirdropNotExpired();
    error ZeroAddress();

    /*//////////////////////////////////////////////////////////////
                                 EVENTS
    //////////////////////////////////////////////////////////////*/

    event Claimed(address indexed account, uint256 amount);
    event MerkleRootUpdated(bytes32 indexed oldRoot, bytes32 indexed newRoot);
    event Swept(address indexed token, address indexed to, uint256 amount);

    /*//////////////////////////////////////////////////////////////
                                 STATE
    //////////////////////////////////////////////////////////////*/

    /// @notice The token being airdropped
    IERC20 public immutable token;

    /// @notice Owner who can update root and sweep
    address public immutable owner;

    /// @notice Timestamp after which unclaimed tokens can be swept
    uint256 public immutable expiresAt;

    /// @notice Current merkle root for valid claims
    bytes32 public merkleRoot;

    /// @notice Tracks claimed addresses using a bitmap for gas efficiency
    /// @dev Each uint256 holds 256 claim flags
    mapping(uint256 => uint256) private claimedBitmap;

    /*//////////////////////////////////////////////////////////////
                              CONSTRUCTOR
    //////////////////////////////////////////////////////////////*/

    /// @param _token The ERC20 token to airdrop
    /// @param _merkleRoot Initial merkle root
    /// @param _duration How long the airdrop lasts (seconds)
    constructor(address _token, bytes32 _merkleRoot, uint256 _duration) {
        if (_token == address(0)) revert ZeroAddress();
        
        token = IERC20(_token);
        merkleRoot = _merkleRoot;
        owner = msg.sender;
        expiresAt = block.timestamp + _duration;
    }

    /*//////////////////////////////////////////////////////////////
                              CLAIM LOGIC
    //////////////////////////////////////////////////////////////*/

    /// @notice Claim airdrop tokens
    /// @param index Unique index for this claim (used for bitmap)
    /// @param amount Amount of tokens to claim
    /// @param proof Merkle proof proving the claim
    function claim(uint256 index, uint256 amount, bytes32[] calldata proof) external {
        if (block.timestamp > expiresAt) revert AirdropExpired();
        if (isClaimed(index)) revert AlreadyClaimed();

        // Verify merkle proof
        bytes32 leaf = keccak256(bytes.concat(keccak256(abi.encode(index, msg.sender, amount))));
        if (!MerkleProof.verify(proof, merkleRoot, leaf)) revert InvalidProof();

        // Mark as claimed
        _setClaimed(index);

        // Transfer tokens
        token.transfer(msg.sender, amount);

        emit Claimed(msg.sender, amount);
    }

    /// @notice Check if an index has been claimed
    /// @param index The claim index to check
    /// @return True if already claimed
    function isClaimed(uint256 index) public view returns (bool) {
        uint256 wordIndex = index / 256;
        uint256 bitIndex = index % 256;
        uint256 word = claimedBitmap[wordIndex];
        uint256 mask = 1 << bitIndex;
        return word & mask != 0;
    }

    /*//////////////////////////////////////////////////////////////
                              OWNER FUNCTIONS
    //////////////////////////////////////////////////////////////*/

    /// @notice Update the merkle root (for multi-phase airdrops)
    /// @param newRoot The new merkle root
    function setMerkleRoot(bytes32 newRoot) external {
        if (msg.sender != owner) revert NotOwner();
        
        bytes32 oldRoot = merkleRoot;
        merkleRoot = newRoot;
        
        emit MerkleRootUpdated(oldRoot, newRoot);
    }

    /// @notice Sweep unclaimed tokens after expiry
    /// @param to Address to send tokens to
    function sweep(address to) external {
        if (msg.sender != owner) revert NotOwner();
        if (block.timestamp <= expiresAt) revert AirdropNotExpired();
        if (to == address(0)) revert ZeroAddress();

        uint256 balance = token.balanceOf(address(this));
        token.transfer(to, balance);

        emit Swept(address(token), to, balance);
    }

    /// @notice Sweep any ERC20 token (for recovering mistakenly sent tokens)
    /// @param tokenAddress The token to sweep
    /// @param to Address to send tokens to
    function sweepToken(address tokenAddress, address to) external {
        if (msg.sender != owner) revert NotOwner();
        if (to == address(0)) revert ZeroAddress();
        
        // Can only sweep airdrop token after expiry
        if (tokenAddress == address(token) && block.timestamp <= expiresAt) {
            revert AirdropNotExpired();
        }

        uint256 balance = IERC20(tokenAddress).balanceOf(address(this));
        IERC20(tokenAddress).transfer(to, balance);

        emit Swept(tokenAddress, to, balance);
    }

    /*//////////////////////////////////////////////////////////////
                              INTERNAL
    //////////////////////////////////////////////////////////////*/

    function _setClaimed(uint256 index) private {
        uint256 wordIndex = index / 256;
        uint256 bitIndex = index % 256;
        claimedBitmap[wordIndex] |= (1 << bitIndex);
    }
}
