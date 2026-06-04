# TokenVesting

A production-grade **linear ERC-20 token vesting** contract with an optional cliff and optional owner revocation. Built with [Foundry](https://book.getfoundry.sh/), tested to **100% coverage** (lines, statements, branches, functions) including fuzz tests.

## Features

- **Linear vesting** between `start` and `start + duration`
- **Cliff support** — nothing is releasable before `start + cliffDuration`
- **Balance-based accounting** — works correctly even if the contract is funded after deployment; accounts for tokens held + already released
- **Optional revocation** — when enabled, the owner can reclaim unvested tokens; the beneficiary keeps everything vested up to the revoke moment (vesting is frozen, not clawed back)
- **Safety** — `SafeERC20` for non-standard tokens, `ReentrancyGuard` on state-changing transfers, custom errors, full NatSpec

## How it works

```
vested(t) = 0                                           if t < cliff
vested(t) = totalAllocation                             if t >= start + duration
vested(t) = totalAllocation * (t - start) / duration   otherwise

releasable()    = vested(now) - released
totalAllocation = token.balanceOf(this) + released
```

On `revoke()`, the owner is refunded `balance - releasable()`, leaving exactly the
vested-but-unreleased amount in the contract for the beneficiary. Because
`totalAllocation` is balance-based, vesting naturally freezes at the revoke-time value.

## Usage

```bash
forge build          # compile
forge test -vv       # run the full suite
forge coverage       # coverage report
```

### Deploy

Set the environment variables and run the script:

```bash
export TOKEN=0x...            # ERC-20 token address
export BENEFICIARY=0x...      # recipient
export START=1700000000       # unix seconds
export CLIFF_DURATION=2592000 # 30 days, in seconds
export DURATION=31536000      # 365 days, in seconds
export REVOCABLE=true
export OWNER=0x...            # owner (for revocation)

forge script script/Deploy.s.sol:Deploy \
  --rpc-url "$RPC_URL" --private-key "$PRIVATE_KEY" --broadcast
```

After deployment, transfer the tokens to be vested into the contract address.

## Test coverage

| File | Lines | Statements | Branches | Funcs |
|------|-------|-----------|----------|-------|
| `src/TokenVesting.sol` | 100% (33/33) | 100% (45/45) | 100% (10/10) | 100% (5/5) |

17 tests, including 3 fuzz tests (256 runs each) asserting invariants:
- vested amount never exceeds total allocation
- vested amount is monotonic over time
- a release never transfers more than vested

## Security notes

This contract follows common best practices, but **has not been formally audited**.
Review and audit before using with real funds.

## License

MIT
