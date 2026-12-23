# Changelog

## 0.5.0

### Changed

- On `auto` or with no explicit window, the context reading now defaults to
  400k on current native 1M models (Fable, Sonnet 5 and later, Haiku 5.5,
  Opus 4.7 and later) and recalculates the percentage and bar to match. It
  still shows 1M when Claude Code's reported percentage indicates a 1M
  session (such as one resumed past 400k). On those models it omits the
  total when the percentage fits neither window; other models keep their
  full window. Saved sizes and `CLAUDE_CODE_AUTO_COMPACT_WINDOW` work as
  before.
- Removed the advisor segment and its model catalog lookup because Claude
  Code deprecated the advisor feature and turns it off from January 5,
  2027.
