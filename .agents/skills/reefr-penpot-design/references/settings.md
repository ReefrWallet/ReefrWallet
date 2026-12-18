# Settings design

Use the **Screens / Settings** page as the reference for the Mac Settings window and the iPhone Settings navigation stack. Read `Docs/Decisions/ADR-081.md` when checking implementation parity.

## Navigation and controls

- Put **Key Stores** directly below **General**, followed by **Blockchains**. Mac uses the Settings sidebar. iPhone drills in from the Settings list. General holds app-wide settings, including the Mac dApp browser, CoinGecko, and the proxy.
- List one row per blockchain with its account count across networks. The detail switches networks with a segmented **Network** tab bar under the blockchain's logo and name; explorer, API key, and accounts (across key stores) follow the selected network. Key Stores lists local, hardware, and watch-only stores with their type and account count.
- On Mac, use a selectable table and the linked **List Buttons** for neutral **+** and **−** controls. Enable **−** and the relevant **Account Settings…** or **Rename…** action for the selected row.
- On iPhone, put **Edit** and **Done** in the same trailing navigation-bar position. Use the same rows in browse and edit mode. Show green add and red remove controls only in edit mode. In browse mode, tap an account for its RPC settings or a key store for its details.
- In key-store details, offer **Back Up Recovery Phrase…** for eligible local stores and hand off to the existing backup flow, including its authentication.

## Network and account fields

- **Preferred Explorer** controls where transaction links open in the external browser. Keep it separate from provider credentials used for data requests.
- Use a plain editable field for API keys. Show the value during editing and use the standard trailing clear button when it contains text. Clearing is a field edit that takes effect on Save.
- **RPC Node URL** is a per-account override. Use the network’s configured default RPC URL as the placeholder in an empty field. Show a saved override as the field value. Omit the separate default-node helper text.

## Keep the canvas small

- Keep one representative board per platform and meaningful UI state. Preserve iPhone Browse and Edit because their controls differ. Use linked components and sample overrides for different stores or accounts.
- Use the entry controls for the existing Add and Delete flows for accounts and key stores. Keep the shared sheets in their owning flows. Omit outcome boards whose only difference is row data or count.
- Verify prototype targets after consolidation. Keep Edit and Done linked and remove interactions that point to deleted boards.
