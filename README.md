# Merkle Airdrop

A gas-efficient merkle tree-based airdrop contract for ERC20 tokens.

Built with [Foundry](https://book.getfoundry.sh/).

## Features

- **Merkle proof verification**: Only stores a single bytes32 root, not all addresses
- **Bitmap tracking**: Gas-efficient claim tracking (256 claims per storage slot)
- **Expiration**: Unclaimed tokens can be swept after a deadline
- **Updatable root**: Owner can update the merkle root for multi-phase airdrops
- **Token recovery**: Owner can sweep mistakenly sent tokens

## How It Works

Instead of storing every eligible address on-chain (expensive!), we store a single merkle root. Claimants provide a merkle proof that their claim is valid.

```
                    Root
                   /    \
                Hash      Hash
               /    \    /    \
            Leaf₀ Leaf₁ Leaf₂ Leaf₃
```

Each leaf encodes: `keccak256(keccak256(index, address, amount))`

The double-hash prevents second preimage attacks.

## Usage

### Deploy

```solidity
MerkleAirdrop airdrop = new MerkleAirdrop(
    address(token),     // ERC20 token to airdrop
    merkleRoot,         // Merkle root of valid claims
    30 days             // How long until sweep is allowed
);

// Fund it
token.transfer(address(airdrop), totalAmount);
```

### Claim

Users provide their index, amount, and proof:

```solidity
airdrop.claim(
    0,                  // index in the tree
    100e18,             // amount they can claim
    merkleProof         // proof array
);
```

### Check Claim Status

```solidity
airdrop.isClaimed(0);   // Returns true if index 0 has claimed
```

### Owner Functions

```solidity
// Update root for new phase
airdrop.setMerkleRoot(newRoot);

// After expiry, sweep unclaimed tokens
airdrop.sweep(treasury);

// Recover mistakenly sent tokens (non-airdrop tokens anytime)
airdrop.sweepToken(otherToken, treasury);
```

## Generating Merkle Trees

Use a tool like [merkletreejs](https://github.com/merkletreejs/merkletreejs) to generate trees off-chain:

```javascript
const { MerkleTree } = require('merkletreejs');
const keccak256 = require('keccak256');
const { ethers } = require('ethers');

// Your airdrop data
const claims = [
    { index: 0, address: '0xAlice...', amount: '100000000000000000000' },
    { index: 1, address: '0xBob...', amount: '200000000000000000000' },
    // ...
];

// Generate leaves (double-hash to prevent attacks)
const leaves = claims.map(c => 
    keccak256(keccak256(
        ethers.AbiCoder.defaultAbiCoder().encode(
            ['uint256', 'address', 'uint256'],
            [c.index, c.address, c.amount]
        )
    ))
);

const tree = new MerkleTree(leaves, keccak256, { sortPairs: true });
const root = tree.getHexRoot();

// Get proof for a specific claim
const proof = tree.getHexProof(leaves[0]);
```

## Development

### Build

```bash
forge build
```

### Test

```bash
forge test
```

### Test with verbosity

```bash
forge test -vvv
```

### Gas report

```bash
forge test --gas-report
```

## Gas Efficiency

The bitmap approach stores 256 claim flags per storage slot:

| Operation | Gas Cost |
|-----------|----------|
| First claim (cold slot) | ~87k |
| Subsequent claims (warm slot) | ~65k |
| Check if claimed | ~9k |

Compare to mapping(address => bool): ~20k per claim just for storage.

## Security Considerations

- Double-hashing leaves prevents second preimage attacks
- Index parameter prevents proof reuse across different allocations
- Expiration prevents indefinite token lock-up
- Owner is immutable (set at deployment)
- Pull pattern (users claim) is safer than push (contract sends)

## Deployment

Deploy to Base:

```bash
forge create src/MerkleAirdrop.sol:MerkleAirdrop \
  --rpc-url https://mainnet.base.org \
  --private-key $PRIVATE_KEY \
  --constructor-args <token> <merkleRoot> <duration>
```

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
