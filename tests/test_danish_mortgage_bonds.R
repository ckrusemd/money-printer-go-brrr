# Actual Nasdaq response samples: verify definitions, dates and missingness offline.
Sys.setenv(BOOK_AS_OF = "2026-11-30")
source("scripts/book_runtime.R")
source("scripts/analysis/danish_mortgage_bonds.R")
fixture <- jsonlite::fromJSON("tests/fixtures/danish_mortgage_bonds.json")
fail <- function(x) stopifnot(inherits(try(force(x), silent = TRUE), "try-error"))
bonds <- mortgage_select(fixture$catalogue)
stopifnot(nrow(bonds) == 8L, length(unique(bonds$issuer)) == 5L,
          identical(bonds$coupon, c(4, 1, 3, 5, 4, 4, 4, 4)))
bad <- fixture$catalogue; bad$currency[1] <- "EUR"
fail(mortgage_select(bad))
bad <- fixture$catalogue; bad$issuerFullName[1] <- "KommuneKredit"
fail(mortgage_select(bad))
fail(mortgage_select(rbind(fixture$catalogue, fixture$catalogue[1, ])))
fail(mortgage_select(fixture$catalogue[-1, ]))
start <- as.Date("2021-11-26"); end <- as.Date("2026-11-30")
history <- lapply(seq_len(nrow(bonds)), function(i) {
  x <- mortgage_parse_history(fixture$histories[[bonds$instrument[i]]], start, end)
  x$isin <- bonds$isin[i]; x
})
data <- list(instruments = bonds, history = do.call(rbind, history), as_of = end)
latest <- mortgage_latest(data)
nyk <- latest[latest$ISIN == "DK0009541872", ]
dlr <- latest[latest$ISIN == "DK0006358718", ]
stopifnot(nyk$Referencekurs == 96.6566, nyk$Kursdato == "2026-11-30",
          dlr$Referencekurs == 96.7, dlr$Kursdato == "2026-11-24",
          dlr$`Kursalder (kalenderdage)` == 6L,
          # No dated reference price on Nov 30 despite the carried calculation price.
          all(is.na(data$history$price[data$history$isin == dlr$ISIN & data$history$date > as.Date(dlr$Kursdato)])))
data$as_of <- end + 2L
stopifnot(mortgage_latest(data)$Kursstatus[8] == "Ældre end 7 dage")
payload <- fixture$histories[[1]]
payload$data$priceHistory$rows$date[1] <- "2027-01-01"
fail(mortgage_parse_history(payload, start, end))
payload <- fixture$histories[[1]]
payload$data$priceHistory$rows$date[1] <- payload$data$priceHistory$rows$date[2]
fail(mortgage_parse_history(payload, start, end))
payload <- fixture$histories[[1]]
payload$data$priceHistory$rows$priceAPA[1] <- "not a price"
fail(mortgage_parse_history(payload, start, end))
payload$data$priceHistory$rows$priceAPA <- ""
fail(mortgage_parse_history(payload, start, end))
stopifnot(is.na(mortgage_number("")), mortgage_number("4.000") == 4,
          mortgage_number("1,234.50") == 1234.5)
for (metric in c("price", "duration")) {
  p <- plotly::plotly_build(mortgage_bond_chart(data, metric))
  stopifnot(length(p$x$data) == 8L, p$x$layout$xaxis$type == "date")
  for (i in seq_len(8L)) {
    h <- data$history[data$history$isin == bonds$isin[i], ]
    # Plotly compresses runs of missing pairs to one NA separator and removes
    # leading/trailing missing pairs. Assert all observed date/value pairs and
    # every internal break, rather than requiring its internal storage shape.
    y <- as.numeric(p$x$data[[i]]$y)
    observed <- is.finite(h[[metric]]); plotted <- is.finite(y)
    stopifnot(identical(as.character(p$x$data[[i]]$x[plotted]), as.character(h$date[observed])),
              isTRUE(all.equal(y[plotted], h[[metric]][observed], check.attributes = FALSE)),
              sum(!plotted) == sum(diff(which(observed)) > 1L),
              identical(p$x$data[[i]]$connectgaps, FALSE))
  }
}
cat("Danish mortgage identity, price definition, observation dates and duration fixtures passed\n")
