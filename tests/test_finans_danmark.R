source("scripts/book_runtime.R")
source("scripts/analysis/finans_danmark.R")
.book_runtime$mode <- "replay"

catalogue <- fd_catalogue(c("1000", "8000"))
stopifnot(length(catalogue) == 12L, identical(catalogue$LT10$selections[[2]]$var2, "900"),
          identical(catalogue$LT10$selections[[2]]$var3, "920"))

# Observations are decoded by source category, regardless of dimension order,
# and the arrears series ends a quarter earlier than repossessions.
roe <- list(data = data.frame(
  tid = c("2025K2", "2026K2", "2026K3", "2026K3"),
  værdier = c("Restancer (pct.)", "Restancer (pct.)", "Restancer (pct.)",
              "Overtagne ejendomme (antal)"),
  value = c(.12, .10, NA_real_, 14)
), metadata = list(
  VALUES = list(tid = c("2025K2", "2026K2", "2026K3"),
                værdier = c("Restancer (pct.)", "Overtagne ejendomme (antal)")),
  CODES = list(tid = c("2025K2", "2026K2", "2026K3"), værdier = c("150", "160"))
))
rows <- fd_normalize("ROE1", catalogue$ROE1, roe)
arrears <- fd_latest(rows[rows$metric_code == "150", ])
repossessions <- fd_latest(rows[rows$metric_code == "160", ])
stopifnot(arrears$Period == "2026K2", arrears$Unit == "%", arrears[["Change unit"]] == "pp",
          abs(arrears[["Annual change"]] - (-.02)) < 1e-10,
          repossessions$Period == "2026K3", repossessions$Unit == "homes",
          is.na(repossessions[["Annual change"]]), is.na(rows$value[3]))

months <- fd_period(c("2024M02", "2025M02"), "monthly")
stopifnot(months$date[1] == as.Date("2024-02-29"), months$year_ago[2] == "2024M02")
listing <- rows[1:2, ]
listing[c("period", "date", "year_ago")] <- months
listing$unit <- "days"
listing$value <- c(100, 110)
stopifnot(fd_latest(listing)[["Annual change"]] == 10)
listing$unit <- "homes"
listing$value[1] <- 0
stopifnot(is.na(fd_latest(listing)[["Annual change"]]))

ul <- rows
ul$table <- "UL30"
ul$property_code <- "33"
ul$loan_code <- c("111", "222", "111", "222")
ul$metric_code <- c("0", "0", "1", "1")
ul$period <- "2026K3"
ul$value <- c(200, 30, 50, 40)
share <- fd_interest_only_share(ul)
stopifnot(identical(share$value, c(25, NA_real_)), all(share$unit == "%"))

current <- data.frame(period = c("2023M02", "2023M03", "2023M04"), value = c(15268, 19124, 20000))
historical <- data.frame(period = c("2023M02", "2023M03"), value = c(15333, 19205))
overlap <- fd_offers_overlap(setNames(list(current, historical), c("LT10/00/000//000", "LT1/00/all//4")))
stopifnot(identical(overlap$difference, c(-81, -65)))

# A failed postcode batch and a code absent from the source do not drop a valid series.
membership <- data.frame(postcode = sprintf("%04d", 1000:1020), region = "Copenhagen")
postcode <- rows[1L, ]
postcode$table <- "BM021"
postcode$area_code <- "1000"
postcode$area <- "1000-1499 Kbh.K."
postcode$geography <- "postcode"
postcode$metric_code <- "SALG"
postcode$unit <- "homes"
fixture_fetch <- function(table, spec, selection) {
  if (table == "BM021" && length(selection$var1) == 20L) {
    return(list(data = postcode, missing_areas = "1001", updated = "Example timestamp"))
  }
  stop("Simulated unavailable batch")
}
collected <- suppressMessages(fd_collect(membership, fixture_fetch))
status <- collected$availability
stopifnot(nrow(collected$latest) == 1L, collected$latest$Area == "1000-1499 Kbh.K.",
          status$Status[status$Table == "BM021"] == "Partial coverage",
          status[["Absent area codes"]][status$Table == "BM021"] == "1001",
          sum(status$Status == "Unavailable") == 11L)
cat("Finans Danmark period, units, matching, overlap and partial-coverage fixtures passed\n")
