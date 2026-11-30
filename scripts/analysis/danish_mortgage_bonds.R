# Dated Nasdaq CPH observations for a fixed, explicitly selected ISIN universe.
# No loan-disbursement quotes, synthetic prices or locally modelled durations.
mortgage_watchlist <- function() {
  data.frame(
    isin = c("DK0009541872", "DK0009522815", "DK0009535478", "DK0009539116",
             "DK0004629342", "DK0002059237", "DK0009413528", "DK0006358718"),
    issuer = c(rep("Nykredit Realkredit A/S", 4), "Realkredit Danmark A/S",
               "Nordea Kredit Realkreditaktieselskab", "Jyske Realkredit A/S", "DLR Kredit A/S"),
    coupon = c(4, 1, 3, 5, 4, 4, 4, 4), stringsAsFactors = FALSE)
}

mortgage_number <- function(x) {
  x <- trimws(as.character(x))
  missing <- is.na(x) | x %in% c("", "-", "--")
  value <- suppressWarnings(as.numeric(gsub(",", "", x, fixed = TRUE)))
  if (any(!missing & !is.finite(value))) stop("Invalid Nasdaq numeric observation")
  value[missing] <- NA_real_
  value
}

mortgage_json <- function(path, query) {
  response <- httr::GET(paste0("https://api.nasdaq.com/api/nordic/", path),
    query = query, httr::timeout(30), httr::add_headers(
      `User-Agent` = paste("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36",
                          "(KHTML, like Gecko) Chrome/156.0.0.0 Safari/537.36"),
      Accept = "application/json, text/plain, */*", `Accept-Language` = "en-US,en;q=0.9",
      Origin = "https://www.nasdaq.com", Referer = "https://www.nasdaq.com/"))
  httr::stop_for_status(response)
  jsonlite::fromJSON(httr::content(response, as = "text", encoding = "UTF-8"))
}

mortgage_catalog <- function() {
  book_fetch("Nasdaq CPH mortgage-bond catalogue", list(category = "CPH_MM", size = 500L), function() {
    pages <- list(); total <- NULL; count <- NULL
    for (page in seq_len(20L)) {
      payload <- mortgage_json("screener/mortgage-bonds", list(
        tableonly = "false", lang = "en", size = 500L, page = page, category = "CPH_MM"))
      pagination <- payload$data$pagination
      rows <- payload$data$instrumentListing$rows
      if (is.null(total)) {total <- pagination$total; count <- pagination$totalPages}
      if (length(total) != 1L || length(count) != 1L || is.na(total) || is.na(count) ||
          total < 1L || count < 1L || count > 20L || pagination$page != page ||
          pagination$total != total || pagination$totalPages != count ||
          !is.data.frame(rows) || !nrow(rows)) stop("Incomplete Nasdaq catalogue page")
      pages[[page]] <- rows
      if (page == count) break
    }
    rows <- do.call(rbind, pages)
    required <- c("isin", "orderbookId", "issuerFullName", "couponRate", "expirationDate", "currency", "symbol")
    if (!all(required %in% names(rows)) || nrow(rows) != total || anyDuplicated(rows$orderbookId))
      stop("Incomplete or duplicate Nasdaq instrument catalogue")
    rows
  })
}

mortgage_select <- function(catalog, watchlist = mortgage_watchlist()) {
  if (anyDuplicated(watchlist$isin)) stop("Duplicate watchlist ISIN")
  selected <- lapply(seq_len(nrow(watchlist)), function(i) {
    row <- catalog[catalog$isin == watchlist$isin[i], , drop = FALSE]
    if (nrow(row) != 1L || row$currency != "DKK" || row$issuerFullName != watchlist$issuer[i] ||
        is.na(mortgage_number(row$couponRate)) || mortgage_number(row$couponRate) != watchlist$coupon[i] ||
        !grepl("^TX[0-9]+$", row$orderbookId)) stop("Mortgage watchlist identity mismatch: ", watchlist$isin[i])
    maturity <- as.Date(row$expirationDate)
    if (is.na(maturity) || maturity <= book_date()) stop("Watchlist requires an unexpired bond: ", row$isin)
    data.frame(isin = row$isin, instrument = row$orderbookId, issuer = row$issuerFullName,
               symbol = row$symbol, coupon = mortgage_number(row$couponRate), maturity = maturity)
  })
  do.call(rbind, selected)
}

mortgage_parse_history <- function(payload, start, end) {
  rows <- payload$data$priceHistory$rows
  required <- c("date", "priceAPA", "duration", "yield", "ycp")
  if (!is.data.frame(rows) || !nrow(rows) || !all(required %in% names(rows)))
    stop("Missing Nasdaq mortgage price/duration history")
  date <- as.Date(rows$date)
  if (anyNA(date) || anyDuplicated(date) || any(date < start | date > end))
    stop("Invalid, duplicate or out-of-window Nasdaq observation date")
  result <- data.frame(date = date, price = mortgage_number(rows$priceAPA),
    duration = mortgage_number(rows$duration), yield = mortgage_number(rows$yield),
    calculation_price = mortgage_number(rows$ycp))
  if (any(result$price <= 0, na.rm = TRUE) || any(result$duration < 0, na.rm = TRUE) ||
      !any(is.finite(result$price)) || !any(is.finite(result$duration)))
    stop("Invalid or unavailable Nasdaq price/duration observations")
  result[order(result$date), ]
}

mortgage_bond_data <- function() {
  instruments <- mortgage_select(mortgage_catalog())
  end <- book_date(); start <- end - 5L * 366L
  history <- lapply(seq_len(nrow(instruments)), function(i) {
    instrument <- instruments$instrument[i]
    rows <- book_fetch("Nasdaq CPH mortgage price and duration", list(
      instrument = instrument, isin = instruments$isin[i], fromDate = as.character(start),
      toDate = as.character(end), assetClass = "MORTGAGE_BONDS"), function() {
        payload <- mortgage_json(paste0("instruments/", instrument, "/price-history"), list(
          assetClass = "MORTGAGE_BONDS", lang = "en", fromDate = as.character(start), toDate = as.character(end)))
        mortgage_parse_history(payload, start, end)
      })
    rows$isin <- instruments$isin[i]
    rows
  })
  result <- list(instruments = instruments, history = do.call(rbind, history), as_of = end)
  evidence <- Sys.getenv("BOOK_RESULTS_DIR", "")
  if (nzchar(evidence)) book_save_rds(result, file.path(evidence, "danish-mortgage-bonds.rds"))
  result
}

mortgage_latest <- function(data) {
  rows <- lapply(seq_len(nrow(data$instruments)), function(i) {
    bond <- data$instruments[i, ]; h <- data$history[data$history$isin == bond$isin, ]
    price <- tail(h[is.finite(h$price), ], 1)
    duration <- tail(h[is.finite(h$duration), ], 1)
    age <- as.integer(data$as_of - price$date)
    data.frame(Udsteder = bond$issuer, Serie = bond$symbol, ISIN = bond$isin,
      `Kupon (% p.a.)` = bond$coupon, Udløb = as.character(bond$maturity),
      Referencekurs = price$price, Kursdato = as.character(price$date),
      `Kursalder (kalenderdage)` = age,
      Kursstatus = if (age > 7L) "Ældre end 7 dage" else "Seneste observation",
      `Rapporteret varighed (år)` = duration$duration,
      `Varighed: rapportdato` = as.character(duration$date),
      `Effektiv rente på kursdato (% p.a.)` = price$yield,
      check.names = FALSE)
  })
  do.call(rbind, rows)
}

mortgage_bond_chart <- function(data, metric = c("price", "duration")) {
  metric <- match.arg(metric)
  label <- if (metric == "price") "Referencekurs pr. 100 nominelt" else "Nasdaqs rapporterede varighed (år)"
  p <- plotly::plot_ly()
  for (i in seq_len(nrow(data$instruments))) {
    bond <- data$instruments[i, ]
    h <- data$history[data$history$isin == bond$isin, ]
    p <- plotly::add_trace(p, x = as.character(h$date), y = h[[metric]],
      type = "scatter", mode = "lines", connectgaps = FALSE,
      name = paste(bond$symbol, bond$isin, sep = " · "),
      hovertemplate = paste0("%{x|%d-%m-%Y}<br>", label, ": %{y:.3f}<extra>%{fullData.name}</extra>"))
  }
  plotly::layout(p, title = label, yaxis = list(title = label),
    xaxis = list(type = "date", title = "Observationsdato", rangeslider = list(visible = TRUE, thickness = .1),
      rangeselector = list(buttons = list(
        list(count = 1, label = "1 år", step = "year", stepmode = "backward"),
        list(count = 3, label = "3 år", step = "year", stepmode = "backward"),
        list(label = "Alle", step = "all")))),
    legend = list(orientation = "h", x = 0, y = -.55, yanchor = "top", font = list(size = 10)),
    margin = list(b = 220))
}
