# Corpus Ingestion Scripts

Offline Python 3 tooling (zero external dependencies) for building and verifying the read-only `quran.sqlite` corpus bundled inside `AskQuranApp/Resources/quran.sqlite`.

## Source & License

- **API:** [Açık Kuran API v1](https://acikkuran.com/docs/api) (`https://api.acikkuran.com/v1`)
- **License:** [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) (Non-Commercial, ShareAlike, Attribution required)
- **Security:** `ACIKKURAN_API_KEY` is used **strictly at build time** from your local `.env` file and is NEVER committed to Git or bundled into the iOS app.

## Usage

1. Copy `.env.example` to `.env` and set your Açık Kuran API key:

   ```bash
   cp .env.example .env
   ```

2. List available Turkish (`tr`) and English (`en`) translators:

   ```bash
   python3 scripts/build_quran_corpus.py list-authors
   ```

3. Build and verify `AskQuranApp/Resources/quran.sqlite` for your chosen translator IDs:

   ```bash
   python3 scripts/build_quran_corpus.py build \
     --authors 105,112 \
     --default-tr 105 \
     --default-en 112
   ```

   Raw API responses are cached under `scripts/.cache/` (gitignored), so interrupted runs resume seamlessly without burning rate limits.

4. Re-run integrity and FTS5 verification at any time:

   ```bash
   python3 scripts/build_quran_corpus.py verify
   ```

5. Run script unit tests:

   ```bash
   python3 -m unittest discover -s scripts/tests -v
   ```
