# StitchCraft Manual Test Checklist

1. [ ] Email verification: sign up with a QA-prefixed account and verify the email link.
   - Steps: complete signup; open verification email; follow link; log in.
   - Expected: account activates once and only valid verification links work.

2. [ ] Password reset: request reset and complete it from the email link.
   - Steps: request reset; open link; set a new password; log in.
   - Expected: old password fails, new password works, reset link cannot be reused.

3. [ ] Slow mobile network login: use a real Android device on a throttled connection.
   - Steps: sign in, observe loading and retry behavior.
   - Expected: no duplicate login or stuck loading state.

4. [ ] Offline customer creation: create a QA customer with no network.
   - Steps: disable network; create customer; reconnect; sync.
   - Expected: customer syncs once and retains the QA name/phone.

5. [ ] Offline order creation: create a QA order with no network.
   - Steps: disable network; complete all wizard steps; reconnect.
   - Expected: server record is created once; local draft is cleared.

6. [ ] Offline edit sync: edit a QA order offline, then sync.
   - Steps: change stage/details offline; reconnect; verify backend.
   - Expected: no duplicate order and latest edit wins or conflicts clearly.

7. [ ] Shared-phone logout: log out one test account and log in another.
   - Steps: record cached QA data; switch account.
   - Expected: account A data is never visible before account B sync.

8. [ ] App backgrounding during sync: place app in background mid-sync.
   - Steps: start sync; background; resume.
   - Expected: sync resumes/retries without duplicate mutations.

9. [ ] Real camera upload: take a garment/photo image and upload.
   - Steps: use camera; select QA data; upload.
   - Expected: upload succeeds and is accessible only for the test shop.

10. [ ] Gallery upload: choose an image outside the app.
    - Steps: select gallery image; upload.
    - Expected: invalid/oversized files are rejected with useful feedback.

11. [ ] Voice input Hindi: speak customer/order text in Hindi.
    - Steps: activate voice input; speak; submit.
    - Expected: text is readable and no wrong-language key is shown.

12. [ ] Voice input Gujarati: speak customer/order text in Gujarati.
    - Steps: activate voice input; speak; submit.
    - Expected: text is readable and no wrong-language key is shown.

13. [ ] PDF print/share: open a QA invoice and print/share.
    - Steps: use print preview; share PDF.
    - Expected: PDF opens, has intended data, and share target receives it.

14. [ ] WhatsApp share: generate invoice/payment WhatsApp link.
    - Steps: open QA customer invoice; tap WhatsApp.
    - Expected: external intent opens and message contains intended link only.

15. [ ] Push notification: receive an order or stage notification.
    - Steps: trigger a QA event; keep app foreground/background.
    - Expected: notification arrives once and deep-link opens intended record.

16. [ ] Notification permissions: deny, then restore permission.
    - Steps: deny permission; trigger event; enable permission.
    - Expected: app remains usable and settings explain status.

17. [ ] App kill/restart sync: force-stop during an offline mutation.
    - Steps: queue mutation; kill app; reconnect and restart.
    - Expected: outbox remains and retries safely.

18. [ ] Low-end Android performance: run on a 2 GB RAM device.
    - Steps: open dashboard, customer list, order wizard.
    - Expected: no ANRs, crashes, or clipped primary controls.

19. [ ] Slow offline-to-online transition: repeatedly toggle network.
    - Steps: toggle 10 times during sync.
    - Expected: no lost mutations or duplicate server records.

20. [ ] Public invoice phone scan: open a QA invoice share link on a phone.
    - Steps: scan/share link; verify customer-facing fields.
    - Expected: no cost, profit, notes, karigar, internal IDs, or extra PII.

21. [ ] Public invoice revoked/expired: revoke/expire a QA share token.
    - Steps: use old link and an order-ID URL.
    - Expected: old link fails safely and order ID is not accepted.

22. [ ] UPI QR: open a QA invoice with UPI/GSTIN configured.
    - Steps: verify QR can be scanned by payment app.
    - Expected: amount/account details are correct or clearly marked unpaid.

23. [ ] Delivery unpaid prompt: deliver a QA order with unpaid balance.
    - Steps: choose deliver with unpaid balance; try submit without reason.
    - Expected: credit confirmation and reason are required.

24. [ ] Dark/light themes: manually compare every core screen.
    - Steps: switch themes in profile/settings.
    - Expected: text contrast remains readable and controls are not clipped.

25. [ ] en/hi/gu localization: complete core flows in all languages.
    - Steps: switch language; navigate dashboard, customers, orders, ledger.
    - Expected: no raw keys, English mixed into Gujarati/Hindi labels, or overflow.

26. [ ] Staff/karigar role UX: sign in with a real non-owner test account.
    - Steps: open staff, shop settings, ledger/profit, and my jobs.
    - Expected: backend restrictions and visible UI actions match.

27. [ ] Mobile viewport web 375x667: test all major web pages.
    - Steps: open at 375x667 portrait.
    - Expected: no horizontal overflow or inaccessible primary actions.

28. [ ] Accessibility: keyboard and screen-reader pass.
    - Steps: tab through login and core pages; use screen reader.
    - Expected: labels, focus state, and button names are announced.

29. [ ] Download account data: owner downloads QA shop data.
    - Steps: use export/download action; inspect ZIP/JSON.
    - Expected: QA shop data is complete and contains no other shop PII.

30. [ ] Destructive QA-only cleanup: delete/import only after owner approval.
    - Steps: use only the dedicated QA shop; verify deletion scope.
    - Expected: no data outside the dedicated test shop is changed.

31. [ ] Month-end report CSV: open a QA report in Excel.
    - Steps: export CSV with rupee values and Hindi/Gujarati names; open in Excel.
    - Expected: UTF-8 BOM preserves characters, ₹ values render, and columns remain usable.

32. [ ] Outsourcing: delegate a QA order to a partner shop.
    - Steps: delegate; inspect partner view; mark Ready as partner; revoke delegation.
    - Expected: partner sees masked customer data and owner receives the Ready notification.

33. [ ] Multiple orders for one customer.
    - Steps: create two QA orders for the same customer; inspect customer history and balances.
    - Expected: both orders remain distinct and totals/balances are correct.

34. [ ] Session expiry and token refresh.
    - Steps: leave app idle past access-token expiry; resume and perform a read/write.
    - Expected: session refreshes safely or asks to sign in without losing unsynced data.

35. [ ] Local SQLite isolation after switching shops.
    - Steps: sync QA data for shop A; switch to shop B on the same device.
    - Expected: shop A records are hidden and never uploaded under shop B.

## Execution record

Use the case number above to associate each result with its detailed steps.

| ID | Case | Tester | Device | Date | Result (Pass/Fail/Blocked) |
|---|---|---|---|---|---|
| MC-01 | Email verification |  |  |  |  |
| MC-02 | Password reset |  |  |  |  |
| MC-03 | Slow mobile network login |  |  |  |  |
| MC-04 | Offline customer creation |  |  |  |  |
| MC-05 | Offline order creation |  |  |  |  |
| MC-06 | Offline edit sync |  |  |  |  |
| MC-07 | Shared-phone logout |  |  |  |  |
| MC-08 | App backgrounding during sync |  |  |  |  |
| MC-09 | Real camera upload |  |  |  |  |
| MC-10 | Gallery upload |  |  |  |  |
| MC-11 | Hindi voice input |  |  |  |  |
| MC-12 | Gujarati voice input |  |  |  |  |
| MC-13 | PDF print/share |  |  |  |  |
| MC-14 | WhatsApp share |  |  |  |  |
| MC-15 | Push notification |  |  |  |  |
| MC-16 | Notification permissions |  |  |  |  |
| MC-17 | App kill/restart sync |  |  |  |  |
| MC-18 | Low-end Android performance |  |  |  |  |
| MC-19 | Slow offline-to-online transition |  |  |  |  |
| MC-20 | Public invoice phone scan |  |  |  |  |
| MC-21 | Revoked/expired public invoice |  |  |  |  |
| MC-22 | UPI QR |  |  |  |  |
| MC-23 | Delivery unpaid prompt |  |  |  |  |
| MC-24 | Dark/light themes |  |  |  |  |
| MC-25 | en/hi/gu localization |  |  |  |  |
| MC-26 | Staff/karigar role UX |  |  |  |  |
| MC-27 | Web viewport 375x667 |  |  |  |  |
| MC-28 | Accessibility |  |  |  |  |
| MC-29 | Download account data |  |  |  |  |
| MC-30 | Destructive QA-only cleanup |  |  |  |  |
| MC-31 | Month-end report CSV in Excel |  |  |  |  |
| MC-32 | Outsourcing partner order |  |  |  |  |
| MC-33 | Multiple orders per customer |  |  |  |  |
| MC-34 | Session expiry and token refresh |  |  |  |  |
| MC-35 | SQLite isolation after shop switch |  |  |  |  |
