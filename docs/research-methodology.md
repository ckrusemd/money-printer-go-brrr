# Research definitions and model evidence

The editable R notebooks publish a morning brief and deeper interactive chapters.
`scripts/analysis/research_data.R` defines sources, units, frequency, observation
periods and availability metadata. `research_math.R` contains pure transformations;
`research_models.R` performs chronological comparisons; `research_views.R`
provides the charts and tables. Source notebooks retain no execution outputs.

## Sources and comparability

| Theme | Sources and definitions |
| --- | --- |
| Danish construction | StatBank BYGV99: delay-adjusted, seasonally adjusted dwelling counts, permits/starts/completions and construction in progress. BYGV90 gives detailed building-type counts without seasonal adjustment; BYGV80 gives square metres. In-progress construction is a stock; the other phases are flows. Selected residential m² sums detached, terraced/linked and apartment-building completions explicitly. |
| Residential prices | Finans Danmark BM010 realized DKK/m² prices, separate property categories; BIS national house-price indices via FRED; US Case-Shiller CSUSHPISA. Average transaction prices can change with sales composition. PRIS90 measures new-construction producer prices, not resale homes. |
| Purchasing power | Current Danish consumer CPI PRIS01, all items; US CPIAUCNS, plus separately labelled seasonally adjusted CPIAUCSL. PRIS111 and LBESK03 are archived tables and are not used for current observations. Euro-area HICP comes via FRED; Japanese CPI uses OECD COICOP 2018. CPI is not extrapolated more than 100 days after its last observed period. |
| Labour | US PAYEMS counts payroll jobs; CE16OV counts employed people; UNRATE/CIVPART/ICSA measure different labour-market concepts. Danish LBESK103 covers employees under DB25, with history from 2018; AKU100K/AKU101K are quarterly labour-force-survey levels/rates. Country populations, ages and coverage differ. |
| Equities | Yahoo daily completed closes: S&P 500, Nasdaq Composite, Dow, Russell 2000, OMX C25, Euro Stoxx 50 and Nikkei 225. ACWI is an ETF price proxy for global equities. Price growth excludes dividends and investment costs. |
| Rates | FRED Treasury maturities 1m–30y, effective fed funds, TIPS real yield, breakeven compensation and mortgage rates. ECB AAA euro-area spot yields and Finans Danmark weekly mortgage-bond yields describe different instruments; the latter do not form a sovereign yield curve. |
| Danish mortgage bonds | Nasdaq CPH catalogue and individual ISIN histories: eight selected fixed-coupon DKK bonds from five mortgage issuers. Nominal coupon is separate from reported yield. Daily `priceAPA` consolidated reference prices are quoted per 100 nominal, with their own observation dates and calendar-day age. `duration` is shown under its source label in years; the API does not distinguish Macaulay from modified duration. It is not presented as option-adjusted duration. |
| Crypto | Yahoo BTC-USD, ETH-USD and SOL-USD completed daily closes. Native calendar-day histories retain weekends and actual inception dates. Gold is a futures-price reference, not spot gold or a total-return investment. |
| Valuation | OECD housing price/income and price/rent indices. Yale Shiller CAPE is optional: an unavailable source produces an explicit placeholder, not an invented estimate. Dimensionless ratios are not deflated twice. |

Official interfaces: [Statistics Denmark API](https://www.dst.dk/da/Statistik/hjaelp-til-statistikbanken/api),
[Finans Danmark BM010](https://rkr.statistikbank.dk/BM010),
[OECD housing definitions](https://www.oecd.org/en/data/indicators/housing-prices.html),
[FRED/ALFRED API](https://fred.stlouisfed.org/docs/api/fred/series_observations.html),
[ECB yield curves](https://data.ecb.europa.eu/data/datasets/YC).
Finans Danmark downloads use its own anonymous export forms and retain PC-Axis
codes, metadata and raw public responses. `dstcollect` preserves StatBank source
categories and explicit, versioned analytical mappings; it does not equate
incompatible categories or silently splice historical classifications.

`scripts/analysis/danish_mortgage_bonds.R` retrieves all catalogue pages and
validates the fixed watchlist against ISIN, issuer, currency and coupon. Each
build records fresh responses through `book_fetch`; missing required histories
stop publication. Up to five years of each ISIN's available history are retained,
without changing constituents inside a historical series. Reference prices never
fall back to last sale, loan-disbursement quotes or the carried yield-calculation
price (`ycp`). Missing prices/durations stay missing. A reference price older than
seven calendar days is explicitly flagged; the exact age is always displayed.
Reported duration dates may be newer than price dates because Nasdaq can carry
calculations forward. The yield in the table belongs to the reference-price date.
Neither chart is a total-return series. The selected universe is illustrative,
not comprehensive, liquidity-ranked or an investment recommendation.

Primary references: [Nasdaq mortgage-bond market](https://www.nasdaq.com/european-market-activity/mortgage-bonds),
[Nasdaq calculation guidelines, sections 2 and 5](https://www.nasdaq.com/docs/guidelines-for-yield-calculation-january-2016.pdf),
and [Nykredit bond data](https://www.nykredit.com/investor-relations/bond-issuance/bond-data/).

## Historical transformations

Asset return statistics use native observed closes; prices are not filled over
missing exchange sessions for training. Crypto/equity correlations first sample
common observation endpoints and then calculate interval returns, so a weekend
move belongs to the same interval on both sides. Recent returns use the last
observation at or before the requested historical cutoff. Volatility scales with
252 exchange sessions or 365 crypto days. Drawdown and full-history CAGR depend
on the displayed instrument's actual available history.

Real DKK values convert native prices using contemporaneous observed DKK/USD,
USD/EUR or JPY/USD before dividing by Danish CPI. Domestic views use the relevant
consumer index. Historical CPI/FX joins only use periods on or before the price
date; they describe revised purchasing power, not an executable historical
strategy or a claim that same-period CPI was already published. Charts use a
common starting window and explicit rebasing. Future real values are not forecast.

Housing relationships use quarterly price changes and quarterly average
indicators, with a separate annual-change view. Rates change in percentage points;
positive-valued levels use percentage growth. Missing quarters remain missing
before differences and lags are computed. Indicator leads span 0–8 quarters, with
at least 40 complete pairs; rolling correlations require 40 consecutive complete
quarters. BH q-values summarize an exploratory comparison family, not causality;
serial dependence, overlapping annual changes, revisions and many comparisons
limit conventional correlation p-values.

ALFRED initial releases and their recorded release dates are captured for US CPI,
house prices, payrolls and unemployment. Latest-data charts and correlations
remain retrospective. Asset models use their own observed prices; Danish models
use revised series and an explicit reporting gap. These are not presented as
fully vintage-correct macroeconomic backtests.

## Models, selection and uncertainty

Construction targets are total, one-family and multi-dwelling completions and
selected residential completed m², at 3/6/12 months from the edition month. The
unreported gap after the latest construction observation is included in the
model horizon and displayed. Equity horizons are 5/20/63/126/252 native trading
sessions after the last completed close; crypto uses 7/30/90/180/365 calendar days
after its last completed close. No future exchange holiday dates are fabricated.

Candidates are a seasonal-naive construction benchmark or unchanged-price asset
benchmark, ETS for construction/log drift for assets, bounded automatic ARIMA,
and a 100-tree random forest. Forest features are fixed: lagged construction
levels, season and corresponding permits/starts where available (the selected
floor-area aggregate uses its own lags and season); or asset log momentum and volatility.
Asset forest targets are forward log returns, not future absolute levels.
Every supervised target must mature by its training origin. All preprocessing
and scale denominators use training observations only. The minimum initial
histories are 120 construction months, 756 equity sessions and 1,095 crypto days;
windows are bounded at 240/2,520/3,650 observations respectively.

The weekly review uses up to 60 origins spaced 3 construction months, 21 equity
sessions or 30 crypto days. Shorter histories or longer horizons yield fewer
matured comparisons. MAE, RMSE, signed bias, training-scaled MASE and same-origin
benchmark-relative MAE are retained. An alternative must have at least 30 matured
origins, improve MAE by at least 5%, and have a positive 2.5th-percentile
block-bootstrap lower bound on paired MAE improvement. Blocks cover at least
the overlapping forecast horizon, with 399 deterministic replicates. Otherwise
the benchmark remains published. This fixed candidate comparison is not a
guarantee against selection bias or structural change.

80%/95% ranges use empirical out-of-sample residual quantiles from the selected
model and require at least 30 available errors. Historical coverage uses only
errors whose outcomes were available before each forecast origin, with a
conservative construction publication delay. Missing calibration stays missing.
These are empirical ranges, not guaranteed coverage; construction ranges are
nonnegative. Daily selection requires the exact code/lock signature, matching
construction reporting gap and a review no more than eight days old. An absent,
stale or incompatible review falls back to the benchmark. Weekly artifacts are
authenticated against a successful same-repository main workflow and digests.

Tests and render evidence are recorded separately in the acceptance report.
The original Rmds remain a historical comparison baseline. Several old in-sample
timing/all-pairs experiments are intentionally removed from the default edition;
their unchanged methods are not evidence for the new forecasts.

## Postcode residential price trends

The Danish housing notebook downloads BM011 realized prices and BM021 sales counts using the public site's anonymous PX forms. Each selected postcode is retained as a distinct series; central-city postcode ranges are not split. `scripts/config/housing_postcodes.csv` records the intersection of BM011 areas with DST POSTNR2 municipality/postcode metadata (5 December 2026). Copenhagen comprises Landsdel København by and Københavns omegn; North Zealand comprises its statistical district; Aarhus, Aalborg and Odense use municipality membership. A postcode intersecting an area is included in full and flagged when it also extends outside that area. This is a current geographic classification, not a historical boundary reconstruction.

For each property type, regress log DKK/m² on elapsed calendar years. Annualized trend is `100 * (exp(slope) - 1)`. Confidence intervals use a Bartlett Newey–West covariance, bandwidth `floor(4*(n/100)^(2/9))`, actual quarter distances across gaps, finite-sample factor n/(n−2), and normal critical values. Fits require 20 valid quarters over five years. Since-2014 and ten-year comparison windows share their calendar boundaries and require 80% coverage; full-history fits use each series’ available observations; actual observed endpoints and endpoint CAGR are reported separately. Missing, suppressed and nonpositive prices never enter a logarithmic fit. No temporal interpolation, regional averaging or extrapolation is applied.

Real prices divide by complete-quarter mean PRIS01 CPI and multiply by CPI in the latest jointly available price quarter. All types remain separate. Historical methodology differences before 2004, the provisional-price calculation change in 2014, sales-composition changes and revisions prevent interpreting these descriptive trends as constant-quality appreciation or causal estimates. Counts begin in 2004 and are displayed as diagnostics rather than used as regression weights.

PRIS01 currently begins in December 2000, so complete-quarter real-price analysis begins in 2001. Earlier nominal prices remain available; no quarterly CPI history is fabricated from annual data. Full-history regressions therefore have series-specific observed endpoints; use the shared-window comparisons for rankings.

To refresh geographic membership deliberately, run `python3 -B scripts/update_housing_postcodes.py` from the repository root and review the CSV diff before committing. Daily builds use the reviewed CSV rather than silently changing the selected areas. The public export is split into sequential batches of at most 15 postcodes to stay below the form’s cell limit.

### Exponential versus linear fits and the exclusion comparison

Each postcode/property/basis has separate full-history fits with all observations and with quarters 2020 Q2–2023 Q1 excluded. Those are every quarterly observation overlapping the inclusive May 2020–January 2023 interval. Omitted quarters remain on the elapsed-calendar-time axis and their published prices remain visible in the chart’s shaded region. Coverage denominators exclude deliberately omitted quarters; missing prices in other quarters still reduce coverage.

Exponential regression is OLS on log price; annual growth is `100*expm1(slope)`. Linear regression is OLS on DKK/m²; report its slope in DKK/m²/year and `100*slope/intercept`, where the intercept is the fitted price at the first retained observation. This percentage is not constant compound growth. Its confidence interval uses the delta method with the same full HAC covariance matrix. If that fitted starting price is nonpositive, the percentage and its limits are undefined, while the DKK slope remains available. The primary R² for both models is `1 - SSE/SST` on retained original prices; exponential log-scale R² is a separately labelled additional statistic. Endpoint CAGR remains a separate descriptive statistic.

Postcode regressions use the BM011 batches available for the current edition. The housing chapter lists postcode codes from failed batches and displays an unavailable notice if no valid postcode prices arrive. BM021 transaction counts are optional diagnostics. Missing counts remain blank, and failed requests appear in the Data Status appendix. Sequential live export batches are spaced by one second.
