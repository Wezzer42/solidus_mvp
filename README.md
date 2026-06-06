# Solidus Monetary Protocol MVP

Most monetary systems use the same asset for circulation and accumulation.
Solidus tests whether those roles can be separated without breaking the economy.

- **FLOW** — circulation and settlement
- **PRIME** — accumulation and reserve influence, earned from FLOW movement (not
  from hardware, stake, or ex nihilo mint)

PRIME is not created from nothing: earning it requires FLOW to circulate, and
transfer fees move value from active supply into the Reserve.

Short overview: [docs/LITEPAPER.md](docs/LITEPAPER.md). Solidity MVP on Base Sepolia.

Protocol repo: [github.com/Wezzer42/solidus_mvp](https://github.com/Wezzer42/solidus_mvp)

Public testnet UI lives in a separate **`solidus-frontend`** repository (not in this repo).

## Live deployment (Base Sepolia, v3)

Current testnet deployment: enumerable `PrimeMarket`, dual-signal redemption, 50% FLOW reserve pre-seed (`seedReserve`).

> **Pre-audit:** protocol is **fully upgradeable** (proxy implementations;
> stable addresses). Owner can **pause all four proxies** as an emergency kill
> switch (`script/PauseProtocol.s.sol`). **Post-audit:** transition to **immutable** (upgrades
> disabled, parameters frozen). v3 below is a legacy direct deploy — next rollout
> uses upgradeable proxies. Service-wallet/multisig in source not yet on v3.

| Contract | Address | Explorer |
|----------|---------|----------|
| FlowToken | `0x8716ee2506f217Fa09978dF9De66Dce1FFC8057d` | [Basescan](https://sepolia.basescan.org/address/0x8716ee2506f217fa09978df9de66dce1ffc8057d#code) |
| PrimeToken | `0x2ae008f3C2F04B989B08eD0ccB222BAA86a32ABE` | [Basescan](https://sepolia.basescan.org/address/0x2ae008f3c2f04b989b08ed0ccb222baa86a32abe#code) |
| Reserve | `0xb594e23f28CCC4fe0b5ab3Fc29a3EA50eD410388` | [Basescan](https://sepolia.basescan.org/address/0xb594e23f28ccc4fe0b5ab3fc29a3ea50ed410388#code) |
| PrimeMarket | `0x5Ed062d69cE49be159e37a75A657Dbb557539dc4` | [Basescan](https://sepolia.basescan.org/address/0x5ed062d69ce49be159e37a75a657dbb557539dc4#code) |

Chain ID: `84532`. Older v1/v2 deployments are deprecated — see [docs/WHITEPAPER.md](docs/WHITEPAPER.md#live-deployment-base-sepolia).

## Contracts

- `src/FlowToken.sol`: ERC-20 compatible FLOW with fixed supply, transfer fees, activity refresh, and inactivity pressure collection.
- `src/PrimeToken.sol`: non-transferable PRIME. Arbitrary `transfer`, `transferFrom`, and `approve` revert.
- `src/Reserve.sol`: holds FLOW reserve balances and releases FLOW through bounded PRIME redemption.
- `src/PrimeMarket.sol`: FLOW-settlement surface for user-to-user PRIME exchange and redemption routing.
- `src/testnet/TestExchange.sol`: testnet-only P2P FLOW orderbook for arbitrary test ERC-20 assets or native testnet ETH. PRIME is explicitly forbidden as a payment asset.
- `src/testnet/TestToken.sol`: mintable test ERC-20 used for testnet exchange liquidity examples.

## Core deployment parameters

Set in `script/DeploySolidus.s.sol`:

- `FLOW max supply`: `10,000,000,000 FLOW`
- `PRIME cap`: `1,200,000,000 PRIME`
- `owner genesis PRIME allocation`: `20%` of cap (`240,000,000 PRIME`)
- `owner allocation emission treatment`: included in PRIME emission saturation math
- `FLOW transfer fee`: `0.10%`
- `FLOW transfer validity`: only zero-value transfers are rejected
- `inactivity pressure`: `1.00%` after `30 days`
- `max redeem active ratio`: `90% active FLOW`
- `min redeem active ratio`: `40% active FLOW`
- `max release per redemption`: `2.50%` of reserve
- `PRIME redemption`: pro-rata reserve power gated by active-ratio stress or PRIME scarcity
- `PRIME emission`: linear saturation preset with power `1`

## Safety mechanics

- reserve redemption supports `minFlowOut`;
- reserve release budget is enforced per block;
- budget-limited redemption burns only the PRIME required for the actual FLOW release;
- inactivity pressure never applies to Reserve;
- Reserve release pays no FLOW fee and emits no PRIME;
- Reserve cannot hold PRIME or be used as a PRIME mint/burn account;
- `saturationPower` is bounded to prevent transfer-path gas griefing;
- owner genesis PRIME is inside the cap and compresses circulation rewards from launch;
- user FLOW transfers directly to Reserve are forbidden;
- owner-only reserve seeding exists for launch/test liquidity and does not emit PRIME;
- P2P PRIME exchange burns seller PRIME and mints buyer PRIME through `PrimeMarket`;
- FLOW payments inside P2P PRIME settlement do not emit extra PRIME;
- there is no protocol sale of PRIME from reserve.

## Testnet exchange

`TestExchange` is separate from `PrimeMarket`.

- `PrimeMarket`: only FLOW-settled PRIME movement.
- `TestExchange`: user-created FLOW sell orders against arbitrary test currencies.

Order payment asset can be:

- native Base Sepolia ETH, represented by `address(0)`;
- any test ERC-20 token address.

Forbidden payment assets:

- FLOW itself;
- PRIME.

This keeps PRIME out of generic token exchange routes while still letting public testers trade FLOW against test currencies.

`TestExchange` is non-custodial for FLOW orders: placing an order does not escrow FLOW. The seller must keep enough FLOW balance and allowance for the exchange until the order is filled. Execution is atomic: if payment or FLOW transfer fails, the whole fill reverts.

### Live test exchange (Base Sepolia)

| Contract | Address | Explorer |
|----------|---------|----------|
| TestExchange | `0x1808fEC70C50DE3a395d30C51f402012CF51e4bd` | [Basescan](https://sepolia.basescan.org/address/0x1808fec70c50de3a395d30c51f402012cf51e4bd#code) |

Deprecated fixed-rate exchange deployment: `0xe7D2bd8519dA6Ef270a2fF03A3b491796bBd27aE`.

## Run tests

```bash
forge install foundry-rs/forge-std --no-commit
forge test -vvv
```

## Multisig ownership

Use a Safe multisig on the same chain as the protocol. A `2-of-3` threshold is the
recommended minimum for the public testnet.

Set these environment variables:

```bash
MULTISIG_ADDRESS=0x...
FLOW_ADDRESS=0x...
PRIME_ADDRESS=0x...
RESERVE_ADDRESS=0x...
MARKET_ADDRESS=0x...
PRIVATE_KEY=0x...
BASE_SEPOLIA_RPC=https://...
```

Start the two-step transfer from the current owner:

```bash
forge script script/TransferOwnershipToMultisig.s.sol:TransferOwnershipToMultisig \
  --rpc-url "$BASE_SEPOLIA_RPC" --broadcast
```

Then create and execute four Safe transactions, each calling `acceptOwnership()`
on FLOW, PRIME, Reserve, and PrimeMarket. Finally verify ownership:

```bash
forge script script/CheckMultisigOwnership.s.sol:CheckMultisigOwnership \
  --rpc-url "$BASE_SEPOLIA_RPC"
```

After acceptance, only the Safe can change PRIME protocol operators or call any
remaining owner-only function. Do not transfer ownership to an EOA or a Safe on
another network.

Pause, freeze, and upgrade affect four independent proxies. After multisig
ownership, execute their four calls as one atomic Safe batch. The standalone
Forge scripts are intended only while an EOA still owns the deployment.

## Faucet service wallet

The FLOW owner can mark infrastructure addresses, such as the testnet faucet, as
service wallets. A service wallet:

- sends FLOW without transfer fees;
- rejects all incoming FLOW after service status is enabled;
- does not emit PRIME from FLOW transfers;
- rejects PRIME minting even from configured protocol operators;
- is protected from inactivity pressure;
- cannot buy, sell, or redeem PRIME through protocol paths.
- cannot have service status removed, including by the owner multisig.

Use `fundServiceWallet(faucet, amount)` to fund and lock the faucet atomically
without fee or PRIME emission. Once enabled, its FLOW balance can only decrease
through outgoing faucet distributions. PRIME is globally non-transferable, and
the faucet is excluded from PRIME market and redemption paths.

Set `FAUCET_ADDRESS` and `FAUCET_FLOW_AMOUNT` before deployment to fund and
register the faucet automatically. For an existing deployment, register PRIME
restriction first and then execute `fundServiceWallet(faucet, amount)` through
the owner Safe. Complete service-wallet setup before `freezeProtocol()`.

```bash
SERVICE_WALLET_ADDRESS=0x... SERVICE_WALLET_FLOW_AMOUNT=1000000000000000000000000 \
forge script script/SetServiceWallet.s.sol:SetServiceWallet \
  --rpc-url "$BASE_SEPOLIA_RPC" --broadcast
```

Service-wallet status is privileged and must only be granted to protocol
infrastructure. A service wallet can move FLOW without paying the normal
circulation cost.

For normal users, any nonzero outgoing transfer refreshes the sender's
inactivity timer. Receiving FLOW never refreshes activity; the first receipt
only starts the wallet's initial inactivity period, and later receipts do not
reset it. Very small transfers may have a zero FLOW fee after integer rounding,
but still require gas.

The registration is permanent. The service wallet must hold zero PRIME, and
configured PRIME operators cannot mint or burn PRIME on it.

## Repository layout

- `src/`: protocol contracts
- `script/`: deployment and smoke scripts
- `test/`: Forge tests
- `docs/`: whitepaper, litepaper, parameters

## Docs

- [docs/PARAMETERS.md](docs/PARAMETERS.md)
- [docs/WHITEPAPER.md](docs/WHITEPAPER.md)
- [docs/LITEPAPER.md](docs/LITEPAPER.md)
