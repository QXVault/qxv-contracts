# qxv-contracts

Smart contracts (QC-Solidity) for the QXV ecosystem — Quantum X Vault.

> 9 contracts, 225 tests (incl. 22 attack simulations). Replaces ERC-20/ERC-721 with PQC signatures and STARK provenance.

## Contracts

| Contract | Tests | Purpose |
|----------|-------|---------|
| [`QC20.sol`](src/QC20.sol) | 20 | Token standard with PQC signatures on transfer + whitelisted escrow transfer |
| [`QC721.sol`](src/QC721.sol) | 8 | NFT with STARK provenance, royalty, CEI reentrancy-safe transfer |
| [`wQXV.sol`](src/wQXV.sol) | 12 | Wrapped assets: lock/mint/burn/release with on-chain reserves |
| [`Clin.sol`](src/Clin.sol) | 11 | Quantum-clin template: mandatory audit hash on create and mint |
| [`NameRegistry.sol`](src/NameRegistry.sol) | 14 | @name + phone hash + multichain addresses + Merkle root |
| [`Commitments.sol`](src/Commitments.sol) | 24 | **I2 contract layer**: single reveal + reveal_epoch (double-reveal blocked) |
| [`PolicyRegistry.sol`](src/PolicyRegistry.sol) | 23 | **I4 contract layer**: policy_hash + owner + threshold + 5 services (3/5 quorum) |
| [`P2PEscrow.sol`](src/P2PEscrow.sol) | 39 | P2P escrow: buyer/seller/arbiter, dispute, split resolution, platform fee |
| [`OfframpEscrow.sol`](src/OfframpEscrow.sol) | 27 | Fiat off-ramp escrow: complete -> partner, refund -> user |
| [`Deploy.s.sol`](script/Deploy.s.sol) | 25 | DeployScript: deployCode (no EIP-170 overflow), full wiring |
| [`AttackSim.t.sol`](test/AttackSim.t.sol) | 22 | Attack simulations: reentrancy, signature reuse, whitelist escape, double-reveal, threshold bypass, admin takeover, bridge spoofing |

**Total: 236 tests, 0 failed** (225 unit + 11 fuzz × 256 runs).

## Interfaces

- [`src/interfaces/IERC20.sol`](src/interfaces/IERC20.sol) — shared ERC20 interface (used by wQXV, P2PEscrow)

## Build & Test

~~~bash
forge build
forge test
~~~

All 225 tests must pass. CI runs `forge test` on every PR.

## Deploy

~~~bash
# Local (anvil)
anvil
forge script script/Deploy.s.sol:DeployScript --rpc-url http://localhost:8545 --broadcast

# Testnet / Mainnet
export ADMIN=0x...
export BRIDGE=0x...
export FEE_TREASURY=0x...
export INITIAL_SUPPLY=1000000000000000000000000000000
forge script script/Deploy.s.sol:DeployScript --rpc-url $RPC_URL --broadcast --verify
~~~

**DeployScript uses `deployCode` cheatcode** — bytecode is loaded at runtime, not embedded, so the script stays under EIP-170 (24 KB) size limit.

## Wiring (what DeployScript does)

1. Deploys 8 contracts via `deployCode`: QC20, QC721, wQXV, NameRegistry, Commitments, PolicyRegistry, P2PEscrow, OfframpEscrow.
2. **QC20 bootstrap**: temporarily whitelists deployer -> moves full initial supply to `admin` -> removes deployer from whitelist.
3. **QC20 whitelist**: adds P2PEscrow and OfframpEscrow (they can release/burn QXV without PQC signature).
4. **PolicyRegistry**: registers 5 policy services (quorum 3 of 5).
5. **Admin transfer**: transfers admin rights on all 6 admin-controlled contracts from deployer to `admin`.

## Security

### Invariants enforced at contract layer

| # | Invariant | Where |
|---|-----------|-------|
| **I2** | Single reveal + reveal_epoch (double-reveal blocked) | `Commitments.sol` |
| **I4** | Policy hash + threshold (policy necessity) | `PolicyRegistry.sol` |

Full formal proofs (TLA+, Coq, Z3) — see [qxv-formal](https://github.com/QXVault/qxv-formal).

### Attack simulations (22 tests, all blocked)

- **Reentrancy** in `QC721.transfer` — CEI pattern (state before external calls)
- **Reentrancy via malicious ERC20** in `wQXV.lock` and `P2PEscrow.fund` — onlyBridge / onlyAdmin checks
- **Signature reuse** in `QC20.transfer` — `usedSignatures` mapping
- **Whitelist escape** in `QC20.escrowTransfer` — only whitelisted escrow
- **Double-reveal** in `Commitments.markUsed` — `used` flag + epoch check
- **Threshold bypass** in `PolicyRegistry.registerPolicy` — threshold <= active services
- **Admin takeover** — onlyAdmin / onlyCreator / onlyBridge on all sensitive functions
- **Double-complete** in `OfframpEscrow.complete` — status check
- **Non-arbiter resolve** in `P2PEscrow.resolveDispute` — arbiter check + disputed status
- **Bridge spoofing** in `wQXV.mint/release` — onlyBridge + reserves check

### Security hygiene

- `.gitignore` extended: `*.pem`, `*.key`, `*.keystore`, `wallet.json`, `seed-word*`, `.env.*`, etc.
- **Pre-commit hook** (`.git/hooks/pre-commit`): blocks files matching secrets patterns AND files containing `private-key markers` / `seed-word` / `seed-word`. Install: `git config core.hooksPath .git/hooks` (if not already default).
- private-key markerss NEVER stored in repo. Deployer key -> env var or hardware wallet.

## Gas report

Run `forge test --gas-report` for per-function gas costs.

## Status

🟡 **Stage 0–1 (Foundation + Contracts).** All contracts implemented, tested, attack-simulated. Audit pending (Stage 6).

## Docs

- Master document: [qxv-docs](https://github.com/QXVault/qxv-docs)
- Formal verification: [qxv-formal](https://github.com/QXVault/qxv-formal)

## License

MIT (to be added at testnet stage).

