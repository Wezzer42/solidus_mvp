# Solidus Parameter Notes

**Pre-audit (Phase A):** the protocol is **fully upgradeable**. Monetary
parameters and contract logic may change through authorized proxy upgrades.
User-facing contract addresses remain stable.

**Post-audit (Phase B):** the audited deployment **transitions to immutable**.
Upgrades, parameters, service-wallet registration, and additional reserve
seeding are frozen. Emergency pause/unpause and multisig ownership remain.

Parameter tables below describe the current implementation preset. In Phase A,
these values are not permanent — they may change via upgrade until immutability
is declared after audit.

## FLOW

- `maxSupply`: fixed FLOW supply. Deployment preset: `10,000,000,000 FLOW`.
- `transferFeeBps`: FLOW transfer fee sent to Reserve. Suggested MVP range: `5..25 bps`.
- `inactivityPeriod`: time before inactivity pressure can be collected. Deployment preset: `30 days`.
- `inactivityFeeBps`: inactive FLOW pressure moved to Reserve. Suggested MVP range: `25..200 bps`.

Notes:

- User FLOW transfers directly to Reserve are forbidden. Reserve receives FLOW from protocol fees, inactivity pressure, and owner-only launch/test seeding through `seedReserve`.
- `transferFeeBps` cannot be zero. Zero-value transfers are rejected.
- Any nonzero outgoing standard user transfer refreshes the sender's activity state. Very small transfers may produce a zero FLOW fee after integer rounding, but still require an on-chain transaction and gas.
- Receiving FLOW never refreshes activity. A wallet's first receipt starts its inactivity period so newly funded wallets cannot be penalized immediately; later incoming transfers do not reset that period. Faucet distributions and Reserve releases follow the same rule. Service-wallet transfers and owner reserve seeding are not participation.
- `inactivityPeriod` cannot be zero, preventing inactivity pressure from being collected once per block.
- `seedReserve` does not emit PRIME and is not a user interaction path.
- `seedReserve` and service-wallet registration are unavailable after `freezeProtocol()`.
- `fundServiceWallet(account, amount)` atomically funds and permanently locks a testnet service wallet.
- A service wallet can only send FLOW out. It cannot receive FLOW, emit PRIME, pay transfer fees, suffer inactivity pressure, or participate in PRIME market/redemption paths.
- Service-wallet status is irreversible. The wallet must hold zero PRIME before registration, and PRIME operators cannot mint or burn PRIME on it.
- Service wallets are infrastructure exceptions. Granting the status to an economic participant creates a privileged fee-free FLOW route.

## PRIME

- `cap`: hard PRIME cap. Deployment preset: `1,200,000,000 PRIME`.
- `owner genesis allocation`: `20%` of PRIME cap is minted to the deployer at launch. It is included in emission saturation, so circulation rewards start at `20%` saturation.

## Reserve

- `maxRedeemActiveRatioBps`: above this active FLOW ratio, the active-ratio stress signal is zero. Deployment preset: `9000`.
- `minRedeemActiveRatioBps`: below this active FLOW ratio, the active-ratio stress signal is full strength. Deployment preset: `4000`.
- `maxReleaseBps`: maximum reserve released per block budget. Deployment preset: `250`.
- `maxClaimPerPrime`: deprecated compatibility field. It is not used as a hard redemption cap in the current model.

Current redemption model:

- per-PRIME payout is pro-rata reserve power gated by `max(active_ratio_stress, prime_scarcity)`;
- `active_ratio_stress` is `1` at or below `minRedeemActiveRatioBps`, `0` at or above `maxRedeemActiveRatioBps`, and linear between them;
- `prime_scarcity` is `(PRIME cap - PRIME supply) / PRIME cap`;
- budget-free claim is `(reserveBalance * primeAmount / primeSupply) * redemption_signal`;
- final redeem output is additionally throttled by the per-block release budget.
- when a requested redemption exceeds the remaining block budget, only the PRIME required to back the released FLOW is burned; excess PRIME remains with the holder.

Reserve account rules:

- inactivity pressure never applies to the Reserve;
- normal user FLOW transfers directly to Reserve revert;
- Reserve receives FLOW only from protocol fees, inactivity pressure, and owner-only launch seeding;
- Reserve releases FLOW only through PRIME redemption;
- Reserve release pays no FLOW transfer fee and emits no PRIME;
- Reserve cannot hold PRIME, including PRIME minted by a configured protocol operator;
- Reserve owner has no arbitrary FLOW withdrawal function;
- every release is bounded by the remaining per-block release budget.

Bad settings:

- `minRedeemActiveRatioBps >= maxRedeemActiveRatioBps` is invalid.
- very high `maxReleaseBps` can make reserve extraction too fast.
- very low `maxReleaseBps` can leave the system in chronic liquidity starvation.
- high reserve-to-PRIME density with strong scarcity can make early loop farming profitable; this is acceptable only for intentional Prime Rush bootstrap deployments.

## PrimeMarket

- `baseEmissionBps`: PRIME emitted from reward volume before saturation. Deployment preset: `50`.
- `circulationRewardBps`: share of FLOW transfer volume eligible for PRIME emission. Deployment preset: `2000`.
- `saturationPower`: exponent for `(remaining PRIME cap ratio)`. Deployment preset: `1`, contract maximum: `10`.
- `emissionExcludedSupply`: PRIME supply excluded from emission saturation math. Deployment preset: `0`; founder PRIME counts toward saturation.

Notes:

- `emissionExcludedSupply` remains available as a contract parameter, but the deployment preset keeps it at `0`.
- PRIME cap is treated as maximum outstanding supply, not lifetime issuance.
- FLOW payments inside `buyPrimeFromUser` do not emit PRIME. P2P PRIME settlement moves existing PRIME power only.
- FLOW sent by a registered service wallet does not emit PRIME.
- Current deployment parameters start at `20%` saturation because of founder PRIME. With power `1`, `1 FLOW` transfer initially creates about `0.0008 PRIME`; its release value depends on current reserve density, redemption signal, and per-block budget.
- `PrimeToken` owner can assign protocol operators until ownership is moved or governance is hardened. For public live tests, use a multisig or timelock instead of a personal wallet.

Bad settings:

- high `baseEmissionBps` with low `saturationPower` can fill PRIME cap too early.
- high `saturationPower` makes late emission scarce faster.
- `saturationPower > 10` is rejected to keep transfer-path gas bounded.
