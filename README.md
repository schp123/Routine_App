# Routine

Private iPhone-App (SwiftUI, SwiftData, iOS 17+): NEMs und Cremes abhaken, Mahlzeiten per Foto, Befinden, Gewicht aus Apple Health, Training mit Plänen und Pausentimer, Spiegelfotos im Vergleich.

- Kein Server. Fotos und Einträge bleiben auf dem iPhone, der Groq-Key liegt im Schlüsselbund.
- Fotos liest `qwen/qwen3.8-27b`, Texte schreibt `openai/gpt-oss-120b` (beide über Groq, in den Einstellungen änderbar).
- Jeder Push auf `main` baut eine IPA für SideStore. TestFlight läuft mit, sobald die Secrets `ASC_KEY_ID`, `ASC_ISSUER_ID` und `ASC_KEY_P8` gesetzt sind (die Team-ID wird ermittelt).
- Apple Health braucht die TestFlight-Version, die App-ID `de.egler.routine` muss HealthKit eingeschaltet haben.

Schrift: Hanken Grotesk (SIL Open Font License, siehe `Sources/Fonts/OFL.txt`).
