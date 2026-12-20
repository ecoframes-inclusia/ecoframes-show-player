# Security and safety

## Report a problem
Write to **info@ecoframes.gr**, or use "Report a vulnerability" on GitHub. Say which version, what you saw and how to
repeat it. We aim to answer within 7 days. Please give us time to fix a problem before you publish it.

## Know this before a show
The Show Player is an alpha version, under development, made for a laptop at a venue on a closed network.

- **Inclusia Hub's PIN:** changes the Show Player sends to the hub over the network need the hub's PIN. Nothing is
  encrypted: on the same network others can read what the laptop and the hub say to each other.
- **Keys of cloud voices** (spoken subtitles with Google Cloud or Azure): a key typed into Settings is kept in the app's
  settings file on this laptop, in plain text. A key file is read at each request and never copied. Use a key that is
  limited to the text-to-speech service, and keep the laptop's user account to yourself.
- **The OSC remote is off by default.** When you switch it on it listens on this laptop only, unless you allow the
  network; then limit it to the addresses you list.
- **Lights, projectors and sound desks** are controlled with plain network protocols (sACN, Art-Net, OSC, PJLink and
  others) that have no passwords of their own. Keep them on the venue's own network.
- Do not run the show laptop on a public Wi-Fi.

## Safety
The Show Player is not an alarm or an evacuation system. Keep the venue's own safety systems as they are.
