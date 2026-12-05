source("scripts/analysis/research_data.R")

fd_spec <- function(topic, frequency, geography, dimensions, metrics, units, selections, fixed_metric = "") {
  list(topic = topic, frequency = frequency, geography = geography, dimensions = dimensions,
       metrics = metrics, units = units, selections = selections, fixed_metric = fixed_metric)
}

fd_catalogue <- function(postcodes) {
  areas <- c("00", "01", "02", "03", "751", "851", "461")
  homes <- c("1", "2")
  movements <- c(SALG = "Homes sold", ULTIMO = "Homes for sale at quarter-end")
  market_days <- c(duration = "Time to sell")
  offers <- c("000" = "All loan offers", "920" = "Purchase offers",
              "930" = "New construction offers", "940" = "Other-purpose offers")
  housing_dimensions <- c(area = "område", property = "ejendomskategori")
  postcode_dimensions <- c(area = "postnumre", property = "ejendomskategori")
  credit_dimensions <- c(area = "område", property = "ejendomskategori", loan = "låntype")
  query <- function(...) setNames(list(...), paste0("var", seq_along(list(...))))
  housing <- function(geography, dimensions, metrics, units, batches, frequency = "quarterly",
                      fixed_metric = "", topic = "Sales and inventory") {
    fd_spec(topic, frequency, geography, dimensions, metrics, units, batches, fixed_metric)
  }
  blocks <- function(codes, size) unname(split(codes, ceiling(seq_along(codes) / size)))
  list(
    BM020 = housing("area", c(housing_dimensions, metric = "bevægelsestype"), movements,
                    "homes", list(query(areas, homes, names(movements)))),
    BM021 = housing("postcode", c(postcode_dimensions, metric = "bevægelsestype"), movements,
                    "homes", lapply(blocks(postcodes, 20L), query, homes, names(movements))),
    BM030 = housing("area", housing_dimensions, market_days, "days",
                    list(query(areas, homes)), fixed_metric = "duration"),
    BM031 = housing("postcode", postcode_dimensions, market_days, "days",
                    lapply(blocks(postcodes, 35L), query, homes), fixed_metric = "duration"),
    UDB010 = housing("area", c(housing_dimensions, metric = "boliger"),
                     c("6" = "Homes listed at month-end", "7" = "Homes delisted during the month"), "homes",
                     list(query(areas, homes, c("6", "7"))), "monthly", topic = "Listings"),
    UDB020 = housing("area", c(housing_dimensions, metric = "priser"),
                     c("4" = "Asking price", "5" = "Delisting price"), "DKK/m²",
                     list(query(areas, homes, c("4", "5"))), "monthly", topic = "Listings"),
    UDB030 = housing("area", c(housing_dimensions, metric = "tid.på.markedet"),
                     c("8" = "Time on market for listed homes", "9" = "Time on market for delisted homes"),
                     "days", list(query(areas, homes, c("8", "9"))), "monthly", topic = "Listings"),
    UL10 = fd_spec("Mortgage lending", "quarterly", "national", c(credit_dimensions, metric = "datatype"),
                   c("2" = "Gross lending", "4" = "Transfers and redemptions",
                     "1" = "Repayments", "3" = "Net lending"), "DKK bn",
                   list(query("A", c("2", "4", "1", "3"), c("11", "33"),
                              c("111", "222", "333", "444", "555", "666", "777")))),
    UL30 = fd_spec("Mortgage lending", "quarterly", "national", c(credit_dimensions, metric = "afdrag"),
                   c("0" = "Outstanding mortgage balance", "1" = "Interest-only balance"), "DKK bn",
                   list(query("A", c("0", "1"), c("11", "33"),
                              c("111", "222", "333", "444", "555", "666", "777", "888")))),
    LT10 = fd_spec("Loan offers and distress", "monthly", "area",
                   c(housing_dimensions, metric = "lånetilbudstype"), offers, "offers",
                   list(query("00", c("000", "900", "910"), names(offers)),
                        query(setdiff(areas, "00"), "900", "920"))),
    LT1 = fd_spec("Loan offers and distress", "monthly", "national", c(metric = "værdier"),
                  c("4" = "All loan offers (historical)"), "offers", list(query("4"))),
    ROE1 = fd_spec("Loan offers and distress", "quarterly", "national", c(metric = "værdier"),
                   c("150" = "Mortgage arrears rate", "160" = "Repossessed homes"),
                   c("150" = "%", "160" = "homes"), list(query(c("150", "160"))))
  )
}

fd_period <- function(labels, frequency) {
  pattern <- if (frequency == "monthly") "^[0-9]{4}M(0[1-9]|1[0-2])$" else "^[0-9]{4}K[1-4]$"
  if (anyNA(labels) || any(!grepl(pattern, labels))) stop("Unexpected Finans Danmark periods")
  year <- as.integer(substr(labels, 1, 4))
  month <- as.integer(substring(labels, 6))
  if (frequency == "quarterly") month <- month * 3L
  start <- as.Date(sprintf("%04d-%02d-01", year, month))
  data.frame(period = labels, date = research_period_end(start, frequency),
             year_ago = paste0(year - 1L, substring(labels, 5)))
}

fd_normalize <- function(table, spec, response) {
  raw <- response$data
  fields <- c(unname(spec$dimensions), "tid", "value")
  if (!all(fields %in% names(raw))) stop("Unexpected dimensions in ", table)
  decode <- function(name) {
    labels <- as.character(raw[[name]])
    dictionary <- response$metadata$VALUES[[name]]
    codes <- response$metadata$CODES[[name]]
    if (length(dictionary) != length(codes) || anyDuplicated(dictionary)) {
      stop("Invalid category dictionary in ", table, "/", name)
    }
    code <- codes[match(labels, dictionary)]
    if (length(code) != nrow(raw) || anyNA(code)) stop("Unknown category in ", table, "/", name)
    list(code = code, label = labels)
  }
  dimension <- function(role, default = "", label = default) {
    if (role %in% names(spec$dimensions)) return(decode(spec$dimensions[[role]]))
    list(code = rep(default, nrow(raw)), label = rep(label, nrow(raw)))
  }
  time <- fd_period(decode("tid")$code, spec$frequency)
  area <- dimension("area", "00", "Hele landet")
  property <- dimension("property", "all", "All property categories")
  loan <- dimension("loan", "", "All loan types")
  metric <- dimension("metric", spec$fixed_metric)
  labels <- unname(spec$metrics[metric$code])
  if (anyNA(labels)) stop("Unrecognized metric in ", table)
  unit <- if (length(spec$units) == 1L) spec$units else unname(spec$units[metric$code])
  value <- raw$value
  if (!is.numeric(value)) stop("Invalid numerical PX observations in ", table)
  if (nzchar(spec$fixed_metric)) metric$label[] <- paste(unlist(response$metadata$CONTENTS), collapse = " ")
  data.frame(
    table = table, topic = spec$topic, frequency = spec$frequency, geography = spec$geography,
    area_code = area$code, area = area$label, property_code = property$code,
    property = property$label, loan_code = loan$code, loan = loan$label,
    metric_code = metric$code, metric = labels, source_metric = metric$label,
    unit = unit, value = value, time, stringsAsFactors = FALSE
  )
}

fd_series_key <- function(rows) {
  paste(rows$table, rows$area_code, rows$property_code, rows$loan_code, rows$metric_code, sep = "/")
}

fd_interest_only_share <- function(rows) {
  key <- function(x) paste(x$area_code, x$property_code, x$loan_code, x$period)
  total <- rows[rows$table == "UL30" & rows$metric_code == "0", ]
  part <- rows[rows$table == "UL30" & rows$metric_code == "1", ]
  numerator <- part$value[match(key(total), key(part))]
  valid <- is.finite(total$value) & total$value > 0 & is.finite(numerator) &
    numerator >= 0 & numerator <= total$value
  total$value[valid] <- 100 * numerator[valid] / total$value[valid]
  total$value[!valid] <- NA_real_
  total$metric_code[] <- "share"
  total$metric[] <- "Interest-only share of outstanding balance"
  total$source_metric[] <- "UL30 afdragsfrit / alt udlån"
  total$unit[] <- "%"
  total
}

fd_latest <- function(series) {
  reported <- which(is.finite(series$value))
  last <- if (length(reported)) tail(reported, 1L) else NA_integer_
  prior <- series$value[match(series$year_ago[last], series$period)]
  value <- series$value[last]
  unit <- series$unit[1L]
  difference <- unit %in% c("%", "days")
  change <- NA_real_
  if (is.finite(value) && is.finite(prior)) {
    if (difference) change <- value - prior
    else if (prior > 0) change <- 100 * (value / prior - 1)
  }
  data.frame(Table = series$table[1L], Area = series$area[1L], Property = series$property[1L],
             "Loan type" = series$loan[1L], Measure = series$metric[1L],
             Period = series$period[last], Latest = value, Unit = unit,
             "Annual change" = change, "Change unit" = if (unit == "%") "pp" else if (difference) "days" else "%",
             check.names = FALSE)
}

fd_collect <- function(membership = read.csv("scripts/config/housing_postcodes.csv", colClasses = "character"),
                       fetch = fd_fetch_batch) {
  catalogue <- fd_catalogue(unique(membership$postcode))
  observations <- list()
  availability <- list()
  for (table in names(catalogue)) {
    spec <- catalogue[[table]]
    batches <- vector("list", length(spec$selections))
    missing <- character()
    updated <- character()
    for (i in seq_along(spec$selections)) {
      selection <- spec$selections[[i]]
      if (i > 1L && .book_runtime$mode != "replay") Sys.sleep(1)
      batch <- research_optional(paste(table, "batch", i), function() fetch(table, spec, selection))
      if (inherits(batch, "research_unavailable")) next
      batches[[i]] <- batch$data
      missing <- union(missing, batch$missing_areas)
      updated <- union(updated, batch$updated)
    }
    rows <- do.call(rbind, batches)
    succeeded <- sum(!vapply(batches, is.null, logical(1)))
    published <- if (is.null(rows)) character() else rows$period[is.finite(rows$value)]
    status <- if (!length(published)) "Unavailable" else
      if (succeeded < length(batches) || length(missing)) "Partial coverage" else "Available"
    availability[[table]] <- data.frame(
      Table = table, Status = status, "Successful batches" = succeeded,
      "Requested batches" = length(batches), "Absent area codes" = paste(missing, collapse = ", "),
      "Provider update (Copenhagen)" = paste(updated, collapse = " / "),
      "Latest valid period" = if (length(published)) max(published) else NA_character_,
      check.names = FALSE
    )
    observations[[table]] <- rows
  }
  rows <- do.call(rbind, observations)
  if (is.null(rows) || !nrow(rows)) {
    return(list(series = list(), latest = data.frame(), availability = do.call(rbind, availability)))
  }
  key <- fd_series_key(rows)
  if (anyDuplicated(paste(key, rows$period))) stop("Duplicate Finans Danmark series periods")
  rows <- rbind(rows, fd_interest_only_share(rows))
  series <- split(rows, fd_series_key(rows))
  series <- lapply(series, function(x) x[order(x$date), ])
  latest <- do.call(rbind, lapply(series, fd_latest))
  rownames(latest) <- NULL
  availability <- do.call(rbind, availability)
  latest$Status <- availability$Status[match(latest$Table, availability$Table)]
  latest$Status[is.na(latest$Period)] <- "No published value"
  list(series = series, latest = latest, availability = availability)
}

fd_fetch_batch <- function(table, spec, selection) {
  batch <- book_fetch("Finans Danmark dashboard", list(table = table, selection = selection, format = "PX", schema = 1L),
    function() {
      file <- tempfile(fileext = ".px")
      query <- tempfile(fileext = ".json")
      on.exit(unlink(c(file, query)))
      jsonlite::write_json(selection, query, auto_unbox = TRUE)
      options <- c("--timeout", "20")
      if (spec$geography == "postcode") options <- c(options, "--allow-missing-area")
      status <- system2("python3", c("scripts/research_statbank.py", table, shQuote(query),
                                     shQuote(file), options))
      if (status != 0L) stop("Finans Danmark public export failed for ", table)
      raw <- readBin(file, "raw", n = file.info(file)$size)
      px <- pxR::read.px(file, encoding = "latin1")
      response <- list(data = as.data.frame(px), metadata = px[setdiff(names(px), "DATA")], raw = raw)
      data <- fd_normalize(table, spec, response)
      list(data = data, raw = response$raw, metadata = response$metadata,
           missing_areas = if (spec$geography == "postcode") setdiff(selection$var1, data$area_code) else character(),
           updated = unlist(response$metadata$LAST.UPDATED, use.names = FALSE))
    }, attempts = 2L)
  batch$data <- batch$data[batch$data$date <= book_date(), ]
  batch$data$metric <- unname(spec$metrics[batch$data$metric_code])
  batch
}

fd_offers_overlap <- function(series) {
  current <- series[["LT10/00/000//000"]]
  historical <- series[["LT1/00/all//4"]]
  if (is.null(current) || is.null(historical)) return(data.frame())
  overlap <- merge(current[c("period","value")], historical[c("period","value")],
                   by = "period", suffixes = c("_LT10", "_LT1"))
  overlap <- overlap[is.finite(overlap$value_LT10) & is.finite(overlap$value_LT1), ]
  overlap$difference <- overlap$value_LT10 - overlap$value_LT1
  overlap[order(overlap$period, decreasing = TRUE), ]
}

fd_data_status <- function() {
  results <- Sys.getenv("BOOK_RESULTS_DIR")
  if (!nzchar(results)) return(data.frame())
  path <- file.path(dirname(results), "Finans_Danmark", "table-availability.rds")
  if (file.exists(path)) readRDS(path) else data.frame()
}

fd_explorer <- function(data, topic, membership) {
  catalogue <- fd_catalogue(character())
  tables <- names(Filter(function(spec) identical(spec$topic, topic), catalogue))
  availability <- data$availability[data$availability$Table %in% tables, ]
  table_names <- c(
    BM020 = "Sales and inventory by area", BM021 = "Sales and inventory by postcode",
    BM030 = "Days to sell by area", BM031 = "Days to sell by postcode",
    UDB010 = "Listing counts", UDB020 = "Listing prices", UDB030 = "Listing durations",
    UL10 = "Lending flows", UL30 = "Outstanding balances", LT10 = "Loan offers",
    LT1 = "Historical loan offers", ROE1 = "Arrears and repossessions"
  )
  availability$Topic <- unname(table_names[availability$Table])
  fields <- c("table", "metric_code", "metric", "area_code", "area", "property_code",
              "property", "loan_code", "loan", "unit")
  regions <- split(membership$region, membership$postcode)
  series <- lapply(Filter(function(x) x$table[1L] %in% tables, data$series), function(x) {
    groups <- if (x$geography[1L] == "postcode") regions[[x$area_code[1L]]] else character()
    c(as.list(x[1L, fields]), list(regions = I(unname(groups)), date = I(as.character(x$date)),
                                 value = I(x$value)))
  })
  widget <- plotly::plot_ly(x = as.Date(character()), y = numeric(), type = "scatter", mode = "lines")
  script <- paste(readLines("scripts/analysis/finans_danmark_explorer.js"), collapse = "\n")
  payload <- jsonlite::toJSON(
    list(series = unname(series), tables = availability, regions = unique(membership$region)),
    dataframe = "rows", auto_unbox = TRUE, na = "null", digits = 8
  )
  htmlwidgets::onRender(widget, script, data = as.character(payload))
}

fd_offer_chart <- function(series) {
  keys <- c("LT10/00/000//000", "LT1/00/all//4")
  labels <- c("LT10 · national total", "LT1 · discontinued national series")
  plot <- plotly::plot_ly()
  for (i in seq_along(keys)) {
    x <- series[[keys[i]]]
    if (is.null(x)) next
    plot <- plotly::add_lines(plot, x = x$date, y = x$value, name = labels[i], connectgaps = FALSE,
                             inherit = FALSE)
  }
  if (all(!keys %in% names(series))) {
    return(IRdisplay::display_markdown("National loan offer histories are unavailable for this edition."))
  }
  plotly::layout(plot, xaxis = list(type = "date"),
                 yaxis = list(title = "Loan offers"), legend = list(orientation = "h", y = -.24))
}
