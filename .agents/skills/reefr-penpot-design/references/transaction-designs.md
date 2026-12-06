# Chain transaction designs

Each `Screens / Transaction / <Chain>` page owns its `<Chain> Transaction Parameters` set. Use `Platform` (`Mac`, `iOS`) and `Usecase` to select the relevant master. All seven sets include `Fees` for transfers. Cardano, Tron, and Solana also own `Staking Fees`. Tron and Ethereum own `Revoke Fees`. The former shared **Fees** container on **Components** has been retired.

Cardano, Tron, and Ethereum have dedicated Mac and iPhone Send flows on their chain pages. Solana, Bitcoin, Sui, and Aptos have parameter and fee masters on their chain pages. Look for existing assembled sheets on the platform pages when working on those chains. ADR-042 describes the unified Send and signing layout. The chain pages reflect the current Penpot component locations and visuals.

## Shared Send conventions

- On iPhone, align the **From** label with the first line of the address and place the key store and account name underneath. Use the same alignment for **Account** rows on signing sheets that show an address and account name.
- Put a secondary **Balance** caption below **Token**. On Mac, align it with the leading edge of the selector. On iPhone, right-align it inside the Token row above its divider. Use linked **Label Secondary** styling and the selected asset’s denomination.
- On iPhone, use **Label Primary** for populated **Amount** and **Receiver** or **Recipient** values. Use a secondary color for address placeholders. Keep the linked **MAX** and address book accessories in the accent color.
- When a sheet has **Estimate Fees**, place it at the leading edge of the Mac bottom action bar. Keep **Cancel** and **Next** at the trailing edge. On iPhone, keep **Cancel** and **Next** in the header and place **Estimate Fees** above the home indicator in the bottom action bar.

## Cardano Send

Use `Transfer`, `Transfer Native Asset`, `Transfer / 2 Recipients`, or `Transfer / 3 Recipients` from **Cardano Transaction Parameters**.

- Give **From** its own section. Title the next section **Transfer** in the single-recipient state and **Recipient 1** once a second recipient appears. Each recipient has its own **Token**, **Amount**, and **Recipient** fields. The native-asset transfer also uses **Recipient**.
- On Mac, put **Add Recipient** at the leading edge of the fixed bottom action bar, with **Cancel** and **Next** at the trailing edge. On iPhone, keep **Cancel** and **Next** in the header. Put **Add Recipient** immediately after the last recipient and before Fees. Use a linked `Form Row` with `Platform: iOS`, `Kind: Button`, `Position: Single`, and `State: Enabled`. Set the inner row’s flex justification to `center` and fill the surrounding spacing with **Surface Grouped**.
- Use the secondary **Remove Recipient** action in multi-recipient states. On Mac, right-align it below each recipient’s fields. On iPhone, center it in the last row of each recipient’s table section.
- Keep transfer fees to two disabled, read-only rows, **Network fee** and **Transaction cost (USD)**. Use the Mac `Sheet Buttons` variant with `Estimate: No`. Verify both fee values and their disabled appearance after switching nested variants.
- Use text and the platform selection indicator in **Pool Row** and **DRep Row**. Mac uses radio buttons and iPhone uses checkmarks.

## Tron and Ethereum Send

- Match the chain’s existing fee fields and leave the unestimated value slots blank. On Tron, **Adding a note increases the network fee.** appears below the fee rows when **Note** is present. On Ethereum, preserve the gas units and keep the full **Max priority fee per gas (gwei)** label on one line on Mac. The Ethereum Mac Send examples are 520 px wide with 480 px content and a 210 px label column shared by the transfer and fee rows.
- Tron supports **Add Data** and **Add Note**, in that order. Ethereum supports **Add Data** and reuses the linked Data section. Use **Enter call data** for the editor placeholder on both chains.
- On Mac, put the Add actions after **Estimate Fees**. Keep each Add action visible and use its disabled variant while its section is open. Right-align the secondary Remove action below the editor.
- On iPhone, use centered grouped table rows. Replace an Add row in place with its section when opened. Use a **Single** row for the remaining Add action and place the secondary Remove action in the last row of the open section. Keep the **Surface Grouped** fill behind the 8 px gap between Tron’s optional sections so the dimmed backdrop stays outside the sheet.
- Wire each Add action to its expanded state and each Remove action back to the state with that section closed. Recheck nested Remove links after moving or resizing a linked master.

## Prototype scroll states

- Keep Cardano’s Mac and iPhone flows starting on the single-recipient boards. In View Mode, **Add Recipient** advances through the two- and three-recipient examples.
- Cardano’s three-recipient boards and Tron’s Note and Data boards use a clipped **Scrollable transfer viewport** and a taller **Transfer content** board. Keep the Mac title and bottom actions fixed. On iPhone, keep the header and bottom controls fixed. The form and fee rows scroll, including Cardano’s **Add Recipient**.
- The scrollbar simulates scrolling by navigating between the top and scrolled boards. After changing the form height, set the scrolled content’s vertical offset to `viewport.height - content.height`. Size the thumb in proportion to the visible content and place it at the corresponding end of the rail.
- In View Mode, click through the recipient or optional-field states and scroll to Fees. Check that the fixed controls align across states and that addresses leave room for the address book accessory.
