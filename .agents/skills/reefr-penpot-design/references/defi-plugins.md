# DeFi Plugins in Reefr Wallet UI

Use this reference for DeFi component and screen edits. Follow the user's latest design direction when it changes these examples.

## Page and component structure

- **Screens / DeFi Plugins** has one tall Mac board on the left and one iPhone board on the right. Each shows three Uniswap V3 examples (in range, out of range, and Revert Lend collateral), one Revert Lend loan, and one Hyperliquid portfolio position.
- Reuse the linked Platform variants in **DeFi Uniswap V3 Rows**, **DeFi Revert Lend Rows**, **DeFi Hyperliquid Metrics**, **DeFi Protocol Header**, and **DeFi Account Total** on **Components**. Edit the matching master and check any existing screen-level overrides.
- For implementation parity, check the current Reefr branch and the shared `AccountDefiView` plus the protocol-specific `*PositionView` files under `Sources/Views/Account Details/Defi/`. ADR-075 through ADR-077 describe the plugins. The original implementation check used `defi-plugins`. The combined boards showcase sample states across protocols. The app shows positions for the selected account and network.

## Mac widgets

- Use one aligned grid across the widgets. Uniswap and Revert use four columns. Hyperliquid uses two, aligned with the first and third grid columns. Use 14 pt text throughout the widgets and use linked `Medium` and `Medium Header` typography for weight differences.
- **Uniswap V3** uses two rows. In the first column show the pair and range status together, with the price range below. Use spaces around the range en dash. In the second column show the pooled token amounts with their USD value below. In the third column show USD fees first and the WETH and USDC fee amounts below. APR is in the fourth column.
- Put **Revert collateral** directly below APR on the collateral variant. Match the weight and linked caution color of **Out of range**. Keep the primary position's range status beside its pair.
- **Revert Lend** shows pool, health, debt, and borrow APR as inline label–value text. **Hyperliquid** shows portfolio value and unrealized PnL in the same style. The current single-line cards are 48 pt tall, and the two-line Uniswap cards are 72 pt tall.

## iPhone widgets

- Keep titles left-aligned and values right-aligned. The **Pool** value column shows pair, price range, and status in that order, without a separate status title.
- **Position** labels the pooled token amounts, with the corresponding USD value directly beneath them. Drop the redundant **Pooled assets** title. Match the Mac sample's USD value when the token amounts represent the same position.
- Use **Fees** as the row title. Combine USD fees and available APR into one value, for example `$8.42 · APR: 14.60%`. The out-of-range example displays just `$0.00` when APR is unavailable. Keep the collateral indicator with the iPhone status.
- The current Uniswap layout adds 6 pt between **Pool**, **Position**, and **Fees** relative to the preceding row rhythm. When a card grows, reposition lower sections on the same board and check clearance above the Home Indicator.

## Amount formatting

Check the visible boards and linked component masters against the [UI amount formatting rules](../SKILL.md#format-ui-amounts), including sample overrides.
