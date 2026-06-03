# Reddit `/search` Query Construction — Implementation Spec

Rules for building the query layer of a Reddit topic-search tool against the free `/search` API.

## Endpoint & core params

Use `GET /search.json` for site-wide search, or `GET /r/{subreddit}/search.json` with `restrict_sr=true` to scope to one subreddit.

| Param | Value | Notes |
|-------|-------|-------|
| `q` | query string | Construction rules below |
| `sort` | `relevance` (default) | Others: `new`, `top`, `comments`, `hot` |
| `t` | `all` | Time window: `hour\|day\|week\|month\|year\|all`. Narrow only if freshness matters |
| `limit` | `100` (max) | Use the max and paginate; don't request fewer expecting "wider" results |
| `after` | fullname cursor | From the previous page's last item, for pagination |
| `type` | `link` (default) | `link` = posts, `sr` = subreddits, `user` = users |

## Quotes — the decision rule

**Default: do NOT quote.** Send keywords bare, space-separated. This gives relevance-ranked matching across title + body and keeps the result set wide.

**Quote a segment ONLY when it is a fixed multi-word term** the caller explicitly wants matched exactly — a product name, proper noun, or idiom (e.g. `"strait of hormuz"`). Quoting forces exact-phrase matching and collapses the result count hard, so it is opt-in, never the default.

Never quote the whole query as a convenience. `q="swift gesture conflict"` is a precision query, not a topic search.

## Word count

Send **2–4 content words** after stopword stripping.

- 1 word → too noisy
- 5+ bare words → result count drops sharply

If a query returns too few results, the fix is to **drop a word**, not change sort.

## Stopword stripping (do this before building `q`)

Remove filler that adds length but no matching signal: articles, prepositions, and query-framing words (`how`, `to`, `the`, `a`, `is`, `best`, `vs`, `about`, etc.). A 7-word user phrase usually reduces to ~3 real keywords.

## Boolean operators

Reddit supports `AND`, `OR`, `NOT` — **they must be UPPERCASE**. Lowercase `and`/`or`/`not` are treated as literal search terms and silently break the query. Require a space on both sides (`a AND b`, never `aANDb`).

Rules for the builder:

- **Don't** auto-insert `AND` between every keyword. It kills breadth. Bare space-separated terms already rank multi-term matches higher.
- Use `OR` (wrapped in parentheses) for synonym expansion to *widen* without lengthening: `(usdjpy OR "dollar yen") hedge`
- Use `NOT` or a leading `-` to exclude noise: `tenerife NOT timeshare` or `tenerife -timeshare`
- Parentheses group logic: `(a OR b) AND c`. Apply them whenever `OR` is mixed with other operators.

## Field operators (optional, for precision)

Append as `field:value` with no space after the colon:

- `title:keyword` — match in title only (strong precision boost, low breadth cost)
- `selftext:keyword` — body only
- `author:username`
- `subreddit:name` (alternative to `restrict_sr`)
- `self:yes|no`, `nsfw:yes|no`, `flair:"text"`

## Special characters — escaping rules

1. **URL-encode the entire `q` value** before sending. Spaces → `%20` (or `+`), quotes → `%22`, etc. Use the platform's URL-encoder (`URLSearchParams` or equivalent) so this is automatic — don't hand-roll it.
2. **Strip or neutralize Lucene-reserved characters** from user input unless they are intentional operators. These can break or distort the query:
   ```
   + - && || ! ( ) { } [ ] ^ ~ * ? : \ /  "
   ```
   For a plain topic-search tool, the safe move is to strip everything except letters, digits, spaces, and the operators you deliberately support.
3. **Don't pass raw user punctuation through.** A stray `?`, `:`, or unbalanced `"` from user text will be interpreted as syntax and either error or silently mangle results.
4. If users can type their own operators, **validate balanced quotes and parentheses** before sending; reject or sanitize on failure.

## Behavioral caveat to design around

Reddit buries or omits low-engagement and old posts even when they match the query. A narrow query can return fewer results than actually exist in the corpus. So: default to 2–3 unquoted keywords, lean on `sort=relevance`, and treat thin result sets as a signal to broaden the query — not as proof that nothing exists.

## Summary defaults

> Unquoted, 2–4 stopword-stripped keywords, `sort=relevance`, `t=all`, `limit=100`, URL-encoded, reserved chars stripped.

Quotes, `AND`, and field operators are opt-in precision tools, not defaults.