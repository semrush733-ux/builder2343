# Bot Portal apps (BWP Experts)

Two small Android apps from one project, for https://bot.bwpexperts.com

| App | Package | Opens |
|---|---|---|
| Bot Portal (`user`) | com.bwpexperts.botportal | /portal |
| Bot Control (`admin`) | com.bwpexperts.botportal.admin | /admin |

- The pages come from the server, so a change of the portal needs no new app.
- The address of the server is in one place: `site` in `app/build.gradle.kts`.
- Every push to this branch builds both apps, opens them on an emulator and puts the APKs in the release `bot-portal-latest`.
- Signing: the repository secrets `ANDROID_*`. No key or password is in this code.
