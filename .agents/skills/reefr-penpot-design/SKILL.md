---
name: reefr-penpot-design
description: Create, edit, and verify Reefr Wallet designs in its local Penpot file. Use for Reefr screens, macOS and iOS variants, linked Controls or Foundations styles, and Penpot prototypes. Code-only changes use the repository's implementation workflow.
---

# Reefr Wallet Penpot design

## Open the right file

- Use the local Penpot MCP tools (`mcp__penpot_local__*`). The editor runs at `http://localhost:9001` and the MCP endpoint is `http://localhost:4401/mcp`. Read `high_level_overview` once if needed and use `penpot_api_info` for unfamiliar methods.
- Confirm `penpot.currentFile.name` is **Reefr Wallet UI**, then inspect `penpotUtils.getPages()`. Prefer page IDs when a title might have changed. Read the repository's `AGENTS.md` design rules. ADR-037 records the Penpot design-system conventions, ADR-050 explains the Controls split, and ADR-042 describes Send and signing sheets.
- The file ID is `3bf93e3b-fe88-81bf-8008-dc484a686715`. The team ID is `3bf93e3b-fe88-81bf-8008-dc47ba71f84d`. Construct editor links with `http://localhost:9001/#/workspace?team-id=<team>&file-id=<file>&page-id=<page>`.

| Page | What to look for | ID |
| --- | --- | --- |
| Foundations | Library colors, typography, design tokens, Icons board | `ce180602-f36b-8035-8008-ce3dfc143391` |
| Controls | Buttons, forms, list rows, table headers, navigation bars | `661a1601-d8b0-8069-8008-e341528b9010` |
| Components | Composed features and sheets | `6d3431ab-7cf1-8031-8008-ce3fe8dc2491` |
| Screens / iPhone | Existing Send sheet and Key Stores editing reference | `6d3431ab-7cf1-8031-8008-ce453c3981d4` |
| Screens / Mac | Existing Mac sheet and table references | `661a1601-d8b0-8069-8008-ea14e9fd78ea` |
| Screens / Address Book | Transfer, address picker, iOS editing, and add forms | `637b5aa0-d2d9-8018-8009-0ac77e4b227d` |
| Screens / DeFi Plugins | Side-by-side Mac and iPhone examples for Uniswap V3, Revert Lend, and Hyperliquid | `7f835e8a-0fe9-8020-8009-0b8a52d177eb` |
| Screens / Settings | General, Key Stores, and per-network settings | `8e5032e7-aefe-8046-8009-0fd614d7269b` |
| Screens / Find Accounts | Account discovery sheets and scroll examples for Mac and iPhone | `042c9a7b-ad25-8075-8009-0bc2f55afa03` |
| Screens / Transaction / Cardano | Cardano transaction parameter variants, Fees, and Mac and iPhone Send flows | `8a165752-eff1-8001-8009-0e37b61a33c5` |
| Screens / Transaction / Tron | Tron transaction parameters, fees, and Send flows with Note and Data | `8e5032e7-aefe-8046-8009-0e58114e7142` |
| Screens / Transaction / Ethereum | Ethereum transaction parameters, fees, and Send flows with Call Data | `8e5032e7-aefe-8046-8009-0e6599490b65` |
| Screens / Transaction / Solana | Solana transaction parameters, transfer fees, and staking fees | `8e5032e7-aefe-8046-8009-0e813fdee47f` |
| Screens / Transaction / Bitcoin | Bitcoin transaction parameters and transfer fees | `8e5032e7-aefe-8046-8009-0e813fe06b66` |
| Screens / Transaction / Sui | Sui transaction parameters and transfer fees | `8e5032e7-aefe-8046-8009-0e813fe13c75` |
| Screens / Transaction / Aptos | Aptos transaction parameters and transfer fees | `8e5032e7-aefe-8046-8009-0e813fe1af65` |

## Compose with linked assets

- Build screens from linked composites on **Components** or the feature page that owns them. Build those composites from linked **Controls** and existing composites. Put new primitives on **Controls** and give new controls and composites `Platform` values `Mac` and `iOS`. Add state axes when the UI calls for them. Use text overrides for sample content.
- Start with the closest existing platform sheet. For Send, use the chain's `<Chain> Transaction Parameters` with `Usecase: Transfer`, the matching `Fees`, and the established sheet title and actions. Compose Mac sheets with `Screen Title` and `Sheet Buttons`. Compose iPhone sheets with `iPhone Sheet Header` and `iPhone Sheet Footer`.
- Use the linked Foundations icon at its native size. Keep the **Icons** templates magenta so missed tints stand out. Tint each instance in its consuming component with a linked Foundations color. Apply the tint to the painted child paths, including any strokes, and preserve the icon link and existing opacity. Add another size as a separate icon component when needed.
- Except **MAX** and the blockchain logos (network and token icons), **Icons** templates stand for SF Symbols; the path layer carries the symbol name (e.g. `key.2.on.ring` in `localKey40`). Code renders them with `Image(systemName:)`, not asset-catalog images.
- Apply Foundations typography with `text.applyTypography(libraryTypography)`. Match family, size, weight, and line height to the role. Use existing roles such as **Headline**, **Medium**, **Caption**, and **Small Mono**. The project uses Inter for interface text and Roboto Mono for read-only address displays where the design calls for it. For mixed emphasis, set `Text.characters` first, then apply typography and linked fills to spans with `getRange()`. The local plugin exposes `TextRange.characters` as read-only.
- Link fills and strokes to Foundations colors. Find each asset by both `path` and `name` because names such as `Light` recur. Common roles include **Label Primary**, **Label Secondary**, **Surface**, **Surface Grouped**, **Accent**, **Selection**, and **Separator**. Reuse Foundations spacing, radius, and effect tokens. Apply the `core` shadow tokens `shadow.button.ios` and `shadow.toggle.knob` to the corresponding iOS effects when needed. Check `shape.tokens.shadow` and the resolved opacity after applying the token.

```js
const color = penpot.library.local.colors.find(
  c => c.path === "Surface" && c.name === "Light"
);
shape.fills = [{
  fillColor: color.color,
  fillOpacity: color.opacity ?? 1,
  fillColorRefId: color.id,
  fillColorRefFile: color.libraryId
}];
```

## Format UI amounts

Use numeric rounding for displayed values. Omit comparison and approximation markers such as `<`, `>`, `~`, `±`, and `+/-`, and qualifiers such as `approx.`. For sub-cent USD values show `$0.00` at cent precision, or an explicit value such as `$0.0042` when the magnitude is useful. Keep ordinary mathematical signs that communicate the amount, such as `+` between summed tokens.

## Edit the canvas and prototype

1. Look up exact variants in their owning container. The local library component array may expose only one variant representative per set. Read the container's children, then use `child.component().variantProps` to select the match. Create linked copies with `component.instance()` and use `penpotUtils.createVariantContainer()` when building a new set.
2. Open the page before mutating it with `await penpot.openPage(page)` and verify the active page ID. Cross-page reads are useful for pulling references. Keep navigation, asset edits, screen assembly, and prototype wiring in small calls. After a timeout, inspect the current canvas before retrying.
3. Use `penpotUtils.setParentXY()` inside fixed-layout boards. For flex boards, edit the layout properties and child sizing. Use `resize()` for geometry. Inspect `textBounds` on long titles and addresses after the layout settles.
4. Arrange the requested boards by platform and in flow order. Put alternate states on the canvas when the user wants to see them. Preserve linked components when switching variants and limit cleanup to the requested boards and the prototype links affected by those changes.
5. Wire prototypes after component edits with `shape.addInteraction("click", action)`. Use `navigate-to` between full boards and `open-overlay` for a modal that fits over its parent. The Address Book page uses local Transfer previews so the icon links can reach same-page targets. Component propagation can clear nested interaction overrides. Reopen the screen page and verify the source control, action type, and destination after each source update or variant swap.

## Move main components between pages

- The plugin API reparents within the active page. For a cross-page move, use Cut and Paste in an authenticated Penpot editor. Select the outer container to move an entire variant set. For a subset, select the exact variant boards by ID and keep the source set in place.
- Record the component IDs, variant properties, and linked instances before cutting. Save a file version for recovery. Copy the selection first to verify the editor can populate the clipboard. After Cut, check that the source layer is gone and the clipboard still holds the intended selection before pasting. If the clipboard is empty or stale after Cut, undo Cut on the source page and confirm the masters are restored before retrying.
- Move individual masters one at a time when splitting a set across pages. When folding fee variants into a transaction parameter set, paste into the destination set, keep each `Platform`, and assign the matching `Usecase`. Compare the moved variants against the source inventory, including any staking and revoke fees.
- Pasting into another variant set can create extra properties. Set the intended values and remove only the properties introduced by the paste. Verify that each original component ID resolves through `component.mainInstance()` on the target page and that existing copies still resolve. Run `penpot.currentFile.validate()` for the moved shapes. If a visible master has an invalid main-instance page, cut and paste that master alone into its intended container on the destination page, then recheck its ID and validation result.

## Transaction design reference

Read [references/transaction-designs.md](references/transaction-designs.md) for transaction and fee ownership, shared Send conventions, Cardano’s recipient sections, Tron and Ethereum’s optional fields, and prototype scrolling.

## Address Book reference

Use these details for Address Book work and follow the user's latest design direction.

- The page uses two horizontal flows. **Mac** has Transfer, Address Book, and Add New Address. **iOS** has Transfer, Address Book, Address Book Editing, and Add New Address. The two Transfer boards use the Ethereum Send layout with the linked blue address-book icon beside **Receiver**. In Controls this is the editable **Text Field** with `Accessory: Address Book`, which uses `addressBook16` on Mac and `addressBook24` on iOS.
- Mac uses compact 24 pt rows and **Title**, **Address**, and **Comment** columns. The linked **List Buttons** sit below the table. **+** opens the modal and **−** removes selected saved entries. Show a selected row when **Use Address** needs to be visibly enabled. **Use Address** fills the receiver in the real flow.
- iOS uses a plain, sectionless list with the title, address, and an optional comment stacked within each row. **Edit** replaces the header plus. Editing uses **Done**, red remove controls on saved entries, and a linked green **Add Row** labeled **Add New Address…**. Use **Main / Key Stores / Editing** on **Screens / iPhone** as the precedent.
- Both lists include other wallet-owned addresses on the transfer's blockchain and exclude the sending address. Render owned titles as account name, middle dot, and key store name, for example **Ethereum #1 · Trezor Safe 5**. Leave the comment blank for these rows and reserve removal for saved entries.
- **Add New Address** uses **Title**, **Address**, and **Comment**, with Comment optional. Show a populated variant when the brief calls for **Add** enabled. Use the standard proportional editable-field typography on both platforms. Place the iOS address value inline with its label. A middle ellipsis can keep the sample value on one line.
- The prototype links the Transfer icon to the matching picker. Mac **+** opens the modal and its **Cancel** closes it. On iOS **Edit** goes to Editing, **Done** goes back, **Add New Address…** opens the form, and form **Cancel** returns to Editing.

## DeFi Plugins reference

Read [references/defi-plugins.md](references/defi-plugins.md) for the current Mac and iPhone widget layouts, DeFi amount formatting, and implementation-parity pointers.

## Find Accounts reference

Read [references/find-accounts.md](references/find-accounts.md) for implementation parity, sheet states, and the pinned-chrome scroll examples.

## Settings reference

Read [references/settings.md](references/settings.md) for Settings navigation, platform editing controls, explorer and RPC fields, and which prototype states belong on the canvas.

## Verify before delivery

- Inspect every touched page for overlapping top-level boards, then check sibling positions, text fit, and linked component instances on the edited screens. Try `export_shape` on a representative board or widget to review rendering. If export stalls, check the saved canvas through the live component tree, geometry, and `textBounds`, and report the rendering limitation.
- Audit fills and strokes through the component tree, including nested icon paths and rows revealed by scrolling. Verify the color reference ID and file as well as the resolved value. Search for `#FF00FF` in screen instances and consuming components, including inherited and overridden layers. Magenta on the Foundations icon templates is the expected marker.
- The [Penpot plugin API](https://github.com/penpot/penpot/issues/13437) exposes resolved font properties and omits typography reference IDs. Use `applyTypography()` on the owning component and verify the resolved font family, weight, size, line height, and `textBounds`. Use the editor's text-style control when an existing binding needs independent confirmation. SVG and PNG exports help verify appearance.
- Reopen the screen after changes to a master and verify the final instance text, links, and geometry. A typography update can expose an older text override. Preserve intentional sample overrides and correct stale ones only where the current design requires it. Keep the final report specific to what you verified and link the edited page.

## Recover the local MCP connection

- If the server reports a suspended tab or no connected Penpot instance, check `~/penpot/headless/run.log` and the container status with `docker compose ps --all` from `~/penpot`. The frontend can respond while the headless client is disconnected. When authorized and appropriate, restart the existing client with `launchctl kickstart -k "gui/$(id -u)/com.kervich.penpot-headless"`. Recheck the MCP connection and saved canvas. Plugin `storage` may reset.
- If a restarted client is rejected as a duplicate and the existing connection has a stale heartbeat, confirm the condition in the local bridge logs. When authorized, restart only `penpot-mcp` with `docker compose restart penpot-mcp` from `~/penpot`. Reopen the file and check its revision and expected shapes before retrying an edit. A page can briefly look empty while loading.
- If the runner repeatedly waits for the **MCP** button and the frontend reports an unauthenticated session, have the user sign in. The quickest recovery is to open the authenticated design file in Penpot and click **MCP**. To renew the persistent headless profile, stop the LaunchAgent with `launchctl bootout "gui/$(id -u)/com.kervich.penpot-headless"`, run `/opt/homebrew/bin/node "$HOME/penpot/headless/login.mjs"` for the user's sign-in, close the visible Chromium window, and bootstrap the LaunchAgent again with `launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.kervich.penpot-headless.plist"`.
