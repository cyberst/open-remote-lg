# Support purchases

## Local testing

Select the **Support Local** scheme and an iPhone or iPad simulator in Xcode.
Run to enter demo mode with Settings open. Scroll to About → Buy Me a Coffee.
The scheme uses a local Netherlands storefront with simulated payments.
Use Xcode’s StoreKit transaction manager to delete test transactions between runs.
The normal OpenRemote scheme has no local StoreKit configuration.

- Check all four prices. Cancel a purchase and verify that no badge appears.
- Complete a purchase. Check the note, checkmark and Proud Supporter row in Settings.
  Reopen a purchased tier to read its note. Closing Settings should skip the review prompt.
- Buy a second tier. The badge should keep the earliest valid purchase month.
- Refund the earliest purchase. Check the date moves to the next valid purchase.
  Refund the last purchase and check that the badge disappears.
- Simulate Ask to Buy, approve it later and check the purchase appears.
- Check large text, VoiceOver, Reduce Motion and disabled haptics.
- With prices unavailable, verify the retry action and that the remote still works.

## App Store Connect

Before sandbox testing, activate the Paid Apps Agreement and complete banking and tax
information. Create these non-consumables with Family Sharing off. Choose the Netherlands
as the base storefront for the euro prices. The app displays prices supplied by Apple.

| Display name | Product ID | EUR | English description |
| --- | --- | ---: | --- |
| Espresso | `support.espresso` | 2.99 | Support Open Remote with a badge and an espresso note. |
| Cappuccino | `support.cappuccino` | 4.99 | Get a supporter badge and a cappuccino thank-you note. |
| Coffee & Cake | `support.coffeeandcake` | 9.99 | Get a supporter badge and a coffee and cake note. |
| Breakfast on Me | `support.breakfast` | 19.99 | Get a supporter badge and a breakfast thank-you note. |

Use the **OpenRemote** scheme for sandbox testing. Verify the localized prices,
purchase flow and Restore Purchases after reinstalling and on a second device using
the same sandbox account. Capture the purchase screen for each product’s review
information. Attach all four products to the new app version for the first submission.

## Suggested App Review notes

No TV is required to review purchases. From “Pick your TV”, tap the Settings gear
in the top-right corner. Under About, choose Buy Me a Coffee (or Proud Supporter). Each optional non-consumable is available once and includes a permanent
supporter badge and a distinct thank-you note. Tap a checked item to reread its note.
Restore Purchases is below the list. The food names are symbolic. No physical goods
are delivered. Every TV control is available free of charge.
