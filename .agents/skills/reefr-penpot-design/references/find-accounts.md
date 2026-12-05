# Find Accounts in Reefr Wallet UI

Use this reference for account discovery sheets on **Screens / Find Accounts**.

## Match the implemented flow

- Check the current branch's `AddKeyStoreView`, `AccountDiscoveryModel`, and `AccountDiscoveryView`, plus ADR-078 and ADR-079. The restore flow saves the key first. **Find Accounts** starts discovery after explaining that public addresses are checked with providers. **Skip** keeps the saved key. Software-key restore uses the existing key-store session for discovery.
- The sheet variants show introduction, searching, review, changed selection, incomplete coverage, no results, and an add failure. Results are selected by default. Adding uses the current selection. Present per-network retry or skip reasons alongside results when relevant, and keep the add error inline so the selection can be retried.
- Compose sheets with **Find Accounts Sheet**, **Find Accounts Network Row**, and **Find Accounts Result Row** on **Components**. Reuse **Indeterminate Progress** on **Controls**. Keep Mac and iOS versions paired by state. The app shows each chain's full-color logo, as in the sidebar, where the boards show tinted network icons. On Mac the app keeps its other sheets’ fonts, 20 pt padding, and regular-size system buttons, with no divider above them. The empty-state key uses **Sidebar Secondary Label / Light**.

## Show list scrolling

- Keep sheet chrome fixed while the list moves. The Mac action bar stays below the list. On iPhone, keep the **Add Key Store** header and **Skip** at the top and the primary action in a fixed footer. Use a clipped **Scrollable list viewport** with a taller **List content** board. Show a scrollbar when the list extends beyond the viewport. In the app the list scrolls under the title and buttons, behind the system’s soft scroll edge effect, as the sidebar does. A waiting or running network offers `xmark.circle.fill` to stop it: on Mac on hover, in the spinner’s place; on iOS always. Network rows have no line under the name: every status, including partial, failed, not finished and skipped, sits at the trailing edge in its status color.
- The linked **Find Accounts Scroll Example** variants demonstrate network scanning and account review at **Top of List** and **Scrolled** on both platforms. Use the same sheet geometry and content in each pair. Offset the inner content and move the scroll thumb. The current prototype uses a click on the scroll indicator to jump between the two positions.
- Compare the paired boards in presentation mode. Check that different rows enter the viewport, the header and action bar stay aligned, the actions remain reachable, and the indicator links reach the corresponding board. Run the same Foundations checks on the revealed rows.
