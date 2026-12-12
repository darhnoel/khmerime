# English word list: licence and credits

`en_words.txt` is built by `scripts/english/build_wordlist.py` from the English
frequency data in [wordfreq](https://github.com/rspeer/wordfreq) by Robyn Speer
(DOI [10.5281/zenodo.7199437](https://doi.org/10.5281/zenodo.7199437)).

The word list is licensed under the
[Creative Commons Attribution-ShareAlike 4.0](https://creativecommons.org/licenses/by-sa/4.0/)
licence, like the wordfreq data it comes from. The rest of KhmerIME stays under
its own licence.

wordfreq's data draws on these sources, credited here as its terms ask:

- **SUBTLEX** word lists by Marc Brysbaert et al., freely available at
  <http://crr.ugent.be/programs-data/subtitle-frequencies>.
- **OpenSubtitles** (<http://www.opensubtitles.org/>), via OPUS OpenSubtitles 2018.
- **Google Books Ngram Viewer** (<http://books.google.com/ngrams>).
- **Wikipedia** (<http://www.wikipedia.org>).
- The **Leeds Internet Corpus**, University of Leeds Centre for Translation Studies.
- **ParaCrawl** (<https://paracrawl.eu>).
- NewsCrawl 2014, GlobalVoices and OSCAR web text.

Changes made: kept the 60,000 most frequent English entries, dropped entries with
digits, symbols or accented letters, and stored them one per line in frequency order.
