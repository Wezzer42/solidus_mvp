# Solidus Parameter Notes

All parameters below are immutable after deployment in the current MVP. Treat them as monetary constants, not runtime configuration.

## FLOW

- `maxSupply`: fixed FLOW supply. Deployment preset: `10,000,000,000 FLOW`.
- `transferFeeBps`: FLOW transfer fee sent to Reserve. Suggested MVP range: `5..25 bps`.
- `inactivityPeriod`: time before inactivity pressure can be collected. Deployment preset: `30 days`.
- `inactivityFeeBps`: inactive FLOW pressure moved to Reserve. Suggested MVP range: `25..200 bps`.

Notes:

- User FLOW transfers directly to Reserve are forbidden. Reserve receives FLOW from protocol fees, inactivity pressure, and owner-only launch/test seeding through `seedReserve`.
- `seedReserve` does not emit PRIME and is not a user interaction path.

## PRIME

- `cap`: hard PRIME cap. Deployment preset: `1,200,000,000 PRIME`.
- `owner genesis allocation`: `20%` of PRIME cap is minted to the deployer at launch. This is inside the cap, but excluded from public emission saturation so public circulation rewards start from `0%` saturation.

## Reserve

- `maxRedeemActiveRatioBps`: above this active FLOW ratio, the active-ratio stress signal is zero. Deployment preset: `9000`.
- `minRedeemActiveRatioBps`: below this active FLOW ratio, the active-ratio stress signal is full strength. Deployment preset: `4000`.
- `maxReleaseBps`: maximum reserve released per block budget. Deployment preset: `250`.
- `maxClaimPerPrime`: upper bound on FLOW claim per PRIME. Deployment preset: `5 FLOW`.

Current redemption model:

- per-PRIME payout is linear and capped: `maxClaimPerPrime * max(active_ratio_stress, prime_scarcity)`;
- `active_ratio_stress` is `1` at or below `minRedeemActiveRatioBps`, `0` at or above `maxRedeemActiveRatioBps`, and linear between them;
- `prime_scarcity` is `(PRIME cap - PRIME supply) / PRIME cap`;
- actual claim is also capped by pro-rata reserve backing: `reserveBalance * primeAmount / primeSupply`;
- final redeem output is additionally throttled by the per-block release budget.

Bad settings:

- `minRedeemActiveRatioBps >= maxRedeemActiveRatioBps` is invalid.
- very high `maxReleaseBps` can make reserve extraction too fast.
- very low `maxReleaseBps` can leave the system in chronic liquidity starvation.
- a high `maxClaimPerPrime` with strong scarcity can make early loop farming profitable; this is acceptable only for intentional Prime Rush bootstrap deployments.

## PrimeMarket

- `baseEmissionBps`: PRIME emitted from reward volume before saturation. Deployment preset: `50`.
- `circulationRewardBps`: share of FLOW transfer volume eligible for PRIME emission. Deployment preset: `2000`.
- `saturationPower`: exponent for `(remaining PRIME cap ratio)`. Deployment preset: `4`, contract maximum: `10`.
- `emissionExcludedSupply`: PRIME supply excluded from emission saturation math. Deployment preset: owner genesis allocation, `240,000,000 PRIME`.

Notes:

- `emissionExcludedSupply` is a fixed offset, not a tracked holder bucket. If genesis PRIME is later burned through redemption, the offset does not shrink.
- PRIME cap is treated as maximum outstanding supply, not lifetime issuance.
- FLOW payments inside `buyPrimeFromUser` do not emit PRIME. P2P PRIME settlement moves existing PRIME power only.
- Current deployment parameters are Prime Rush mode: at zero public emission saturation, `1 FLOW` transfer creates about `0.001 PRIME`; with `maxClaimPerPrime = 5 FLOW`, maximum release value is about `0.005 FLOW` against a `0.001 FLOW` transfer fee.
- `PrimeToken` owner can assign protocol operators until ownership is moved or governance is hardened. For public live tests, use a multisig or timelock instead of a personal wallet.

Bad settings:

- high `baseEmissionBps` with low `saturationPower` can fill PRIME cap too early.
- high `saturationPower` makes late emission scarce faster.
- `saturationPower > 10` is rejected to keep transfer-path gas bounded.
