# Public Finans Danmark postcode averages: descriptive trends, never appraisals.
source("scripts/analysis/research_data.R")

housing_px <- function(x, metric, value_name) {
  names(x)[ncol(x)] <- "value"
  names(x) <- make.names(names(x))
  metric <- make.names(metric)
  required <- c("postnumre", "ejendomskategori", "tid", metric, "value")
  if (!all(required %in% names(x))) stop("Unexpected Finans Danmark postcode dimensions")
  out <- data.frame(postcode = sub("[- ].*", "", x$postnumre),
    postcode_label = as.character(x$postnumre), property = as.character(x$ejendomskategori),
    date = research_period_end(as.Date(paste0(sub("K.*", "", x$tid), "-",
      sprintf("%02d", as.integer(sub(".*K", "", x$tid)) * 3L), "-01")), "quarterly"),
    value = suppressWarnings(as.numeric(as.character(x$value))), stringsAsFactors = FALSE)
  names(out)[names(out) == "value"] <- value_name
  key <- paste(out$postcode, out$property, out$date)
  if (anyDuplicated(key)) stop("Duplicate postcode/property/quarter")
  out[order(out$postcode, out$property, out$date), ]
}

housing_download <- function(table, selection) {
  # The public form limits exported cell counts; request small sequential batches.
  codes <- selection$var1
  chunks <- split(codes, ceiling(seq_along(codes)/15L))
  result <- lapply(chunks, function(chunk) {
    query <- selection; query$var1 <- unname(chunk)
    research_rkr(table, query)
  })
  list(data=do.call(rbind,lapply(result, `[[`, "data")),
    metadata=result[[1]]$metadata)
}

housing_data <- function() {
  membership <- read.csv("scripts/config/housing_postcodes.csv", colClasses = "character")
  selection <- list(var1 = unique(membership$postcode), var2 = c("1", "2"), var3 = "REAL")
  prices <- housing_download("BM011", selection)
  selection$var3 <- "SALG"
  sales <- housing_download("BM021", selection)
  p <- housing_px(prices$data, "priser.på.realiserede.handler", "nominal")
  n <- housing_px(sales$data, "bevægelsestype", "sales")
  p$nominal[!is.finite(p$nominal) | p$nominal <= 0] <- NA_real_
  p <- merge(p, n[c("postcode", "property", "date", "sales")],
    by = c("postcode", "property", "date"), all.x = TRUE)
  cpi <- dstcollect::dst_as_tibble(research_dst("PRIS01",
    list(VAREGR="000000",ENHED="100",Tid="*")), "codes")
  dates <- as.Date(cpi$period_end)
  cp <- data.frame(date = research_period_end(dates, "quarterly"), cpi = as.numeric(cpi$value))
  cp <- aggregate(cpi ~ date, cp, function(z) if (length(z) == 3 && all(is.finite(z))) mean(z) else NA_real_)
  p <- p[p$date <= book_date(), ]
  p <- merge(p, cp, by = "date", all.x = TRUE)
  common <- p$date[is.finite(p$nominal) & p$nominal > 0 & is.finite(p$cpi)]
  if (!length(common)) stop("No matching quarterly CPI and postcode prices")
  base_date <- max(common); base <- cp$cpi[cp$date == base_date]
  p$real <- p$nominal / p$cpi * base
  p <- merge(p, membership, by = "postcode", all.x = TRUE)
  list(observations = p, membership = membership, base_date = base_date,
    prices_metadata = prices$metadata, sales_metadata = sales$metadata)
}

housing_fit <- function(x, basis = "nominal", start = min(x$date), end = max(x$date), ranked = FALSE) {
  x <- x[x$date >= start & x$date <= end, ]; x <- x[order(x$date), ]
  total <- round(as.numeric(end - start) / 365.25 * 4) + 1L
  good <- is.finite(x[[basis]]) & x[[basis]] > 0
  d <- x[good, ]; n <- nrow(d)
  span <- if (n > 1) as.numeric(max(d$date) - min(d$date)) / 365.25 else 0
  result <- data.frame(first = if(n) as.character(min(d$date)) else NA_character_,
    last = if(n) as.character(max(d$date)) else NA_character_, n = n, coverage = n / total,
    latest = if(n) tail(d[[basis]], 1) else NA_real_, annual_growth = NA_real_,
    lower = NA_real_, upper = NA_real_, r_squared = NA_real_, endpoint_cagr = NA_real_,
    status = "Insufficient history")
  grid <- x[c("date")]; grid$observed <- x[[basis]]; grid$observed[!good] <- NA_real_; grid$fitted <- NA_real_
  if(n < 20 || span < 5 || (ranked && result$coverage < .8)) return(list(summary=result, fitted=grid))
  d$years <- as.numeric(d$date - min(d$date)) / 365.25
  d$log_price <- log(d[[basis]])
  fit <- stats::lm(log_price ~ years, data=d)
  # Bartlett HAC using actual quarter distances: missing quarters stay gaps.
  X <- model.matrix(fit); U <- X * as.numeric(residuals(fit)); meat <- crossprod(U)
  q <- as.integer(format(d$date,"%Y"))*4L + (as.integer(format(d$date,"%m"))-1L)%/%3L
  lag <- floor(4 * (n / 100)^(2/9))
  if(lag > 0) for(k in seq_len(lag)) {
    j <- match(q-k, q); i <- which(!is.na(j))
    if(length(i)) {a <- crossprod(U[i,,drop=FALSE],U[j[i],,drop=FALSE]); meat <- meat + (1-k/(lag+1))*(a+t(a))}
  }
  bread <- solve(crossprod(X)); se <- sqrt(max(0,(bread %*% meat %*% bread)[2,2]*n/(n-2)))
  b <- coef(fit)[2]; critical <- qnorm(.975)
  result$annual_growth <- 100*expm1(b)
  result$lower <- 100*expm1(b-critical*se); result$upper <- 100*expm1(b+critical*se)
  result$r_squared <- summary(fit)$r.squared
  result$endpoint_cagr <- 100*expm1(log(tail(d[[basis]],1)/d[[basis]][1])/span)
  result$status <- "Estimated"
  # Full calendar grid preserves observed gaps; fitted values are labelled separately.
  grid <- x[c("date")]; grid$observed <- x[[basis]]; grid$observed[!good] <- NA_real_
  grid$fitted <- exp(predict(fit,newdata=data.frame(years=as.numeric(grid$date-min(d$date))/365.25)))
  list(summary=result, fitted=grid)
}

housing_analysis <- function(data) {
  x <- data$observations
  end <- max(x$date); full <- min(x$date)
  windows <- list("Full history"=full,"Since 2014"=as.Date("2014-03-31"),
    "Last 10 years"=as.Date(paste0(as.integer(format(end,"%Y"))-10,format(end,"-%m-%d"))))
  summaries <- list(); traces <- list(); k <- 0L
  groups <- split(x, interaction(x$region,x$postcode,x$property,drop=TRUE))
  for(g in groups) for(basis in c("nominal","real")) for(window in names(windows)) {
    k <- k+1L
    fit <- housing_fit(g,basis,windows[[window]],end,ranked=window!="Full history")
    identity <- data.frame(region=g$region[1],postcode=g$postcode[1],label=g$postcode_label[1],
      property=g$property[1],basis=basis,window=window,cross_boundary=g$cross_boundary[1])
    summaries[[k]] <- cbind(identity,fit$summary)
    if(!is.null(fit$fitted))traces[[k]] <- cbind(identity,fit$fitted)
  }
  list(summary=do.call(rbind,summaries),traces=do.call(rbind,traces),base_date=data$base_date)
}

housing_explorer <- function(analysis) {
  # htmlwidgets renders locally in VS Code and embeds into the static Quarto book.
  s <- analysis$summary; t <- analysis$traces
  groups <- split(t, interaction(t$region,t$postcode,t$property,t$basis,t$window,drop=TRUE))
  payload <- lapply(groups, function(g) c(as.list(g[1,c("region","postcode","label","property","basis","window")]),
    list(date=as.character(g$date),observed=g$observed,fitted=g$fitted)))
  payload <- unname(payload)
  widget <- plotly::plot_ly(x=as.Date(character()),y=numeric(),type="scatter",mode="lines")
  widget <- htmlwidgets::onRender(widget, 'function(el,x,data) {
    var root=el.parentNode, bar=document.createElement("div");
    bar.style="display:flex;flex-wrap:wrap;gap:12px;margin:12px 0"; root.insertBefore(bar,el);
    var controls={}, rows=JSON.parse(data.summary), traces=JSON.parse(data.traces);
    function select(key,label,values) {var l=document.createElement("label");l.textContent=label+" ";
      var s=document.createElement("select");s.setAttribute("aria-label",label);
      values.forEach(function(v){var o=document.createElement("option");o.value=v;o.textContent=v;s.appendChild(o);});l.appendChild(s);
      bar.appendChild(l);controls[key]=s;s.onchange=draw;return s;}
    select("region","Area",Array.from(new Set(rows.map(r=>r.region))));
    select("postcode","Postcode",[]);select("property","Property",Array.from(new Set(rows.map(r=>r.property))));
    select("basis","Prices",["nominal","real"]);select("window","Period",["Full history","Since 2014","Last 10 years"]);
    function draw(){var region=controls.region.value, ps=controls.postcode, old=ps.value;
      var codes=Array.from(new Set(rows.filter(r=>r.region===region).map(r=>r.label)));
      if(Array.from(ps.options).map(o=>o.value).join()!==codes.join()) {ps.innerHTML="";codes.forEach(v=>ps.add(new Option(v,v)));if(codes.includes(old))ps.value=old;
        controls.property.value=region==="Copenhagen"?"Ejerlejlighed":"Parcel-/rækkehus";}
      var match=r=>r.region===region&&r.label===ps.value&&r.property===controls.property.value&&r.basis===controls.basis.value&&r.window===controls.window.value;
      var ss=rows.find(match), tt=traces.find(match)||{date:[],observed:[],fitted:[]};
      Plotly.react(el,[{x:tt.date,y:tt.observed,name:"Observed",mode:"lines",connectgaps:false},
        {x:tt.date,y:tt.fitted,name:"Fitted log-linear trend",mode:"lines",line:{dash:"dash"}}],
        {title:{text:ss&&ss.status==="Estimated"?ps.value+" · "+ss.annual_growth.toFixed(2)+"% per year":"Insufficient history for this selection"},
        paper_bgcolor:"#121a2e",plot_bgcolor:"#17223a",font:{color:"#d9e2f1"},margin:{t:90},
        xaxis:{type:"date"},yaxis:{title:controls.basis.value==="real"?"DKK/m² · constant purchasing power":"DKK/m²"},legend:{orientation:"h",y:-.25}}, {responsive:true});}
    draw();
  }',data=list(summary=as.character(jsonlite::toJSON(s,dataframe="rows",na="null")),
    traces=as.character(jsonlite::toJSON(payload,auto_unbox=TRUE,na="null"))))
  widget
}
