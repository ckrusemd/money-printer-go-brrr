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
  responses <- lapply(seq_along(chunks), function(i) {
    if (i > 1L && .book_runtime$mode != "replay") Sys.sleep(1)
    query <- selection
    query$var1 <- unname(chunks[[i]])
    response <- research_optional(paste(table, "postcode batch", i),
                                  function() research_rkr(table, query))
    if (inherits(response, "research_unavailable")) return(NULL)
    response
  })
  successful <- Filter(Negate(is.null), responses)
  list(
    data = do.call(rbind, lapply(successful, function(response) response$data)),
    metadata = if (length(successful)) successful[[1L]]$metadata else list(),
    missing_postcodes = unname(unlist(chunks[vapply(responses, is.null, logical(1))]))
  )
}

housing_coverage_status <- function(label, missing_postcodes) {
  if (!length(missing_postcodes)) return(paste(label, "downloaded successfully."))
  paste0(label, " have partial coverage. Failed export batches contained these postcode codes: ",
         paste(missing_postcodes, collapse = ", "), ".")
}

housing_sales_table <- function(sales) {
  if (is.null(sales$data)) return(data.frame(
    postcode=character(),property=character(),date=as.Date(character()),sales=numeric()))
  housing_px(sales$data,"bevægelsestype","sales")
}

housing_data <- function() {
  membership <- read.csv("scripts/config/housing_postcodes.csv", colClasses = "character")
  selection <- list(var1 = unique(membership$postcode), var2 = c("1", "2"), var3 = "REAL")
  prices <- housing_download("BM011", selection)
  unavailable <- function() structure(
    list(message = "Finans Danmark BM011 postcode transaction prices are unavailable for this edition."),
    class = "research_unavailable"
  )
  if (is.null(prices$data)) return(unavailable())
  p <- housing_px(prices$data, "priser.på.realiserede.handler", "nominal")
  p <- p[p$date <= book_date(), ]
  p$nominal[!is.finite(p$nominal) | p$nominal <= 0] <- NA_real_
  if (!any(is.finite(p$nominal))) return(unavailable())

  selection$var3 <- "SALG"
  sales <- housing_download("BM021", selection)
  n <- housing_sales_table(sales)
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
    prices_metadata = prices$metadata, sales_metadata = sales$metadata,
    price_status = housing_coverage_status("Postcode transaction prices", prices$missing_postcodes),
    sales_status = if (is.null(sales$data)) {
      "Transaction counts are unavailable for this edition. The price regressions use published prices independently."
    } else {
      housing_coverage_status("Transaction counts", sales$missing_postcodes)
    })
}

housing_fit <- function(x, basis = "nominal", start = min(x$date), end = max(x$date),
                        ranked = FALSE, model = "Exponential", exclude = FALSE) {
  stopifnot(model %in% c("Exponential","Linear"))
  x <- x[x$date >= start & x$date <= end, ]; x <- x[order(x$date), ]
  omitted <- if(exclude) x$date >= as.Date("2020-06-30") & x$date <= as.Date("2023-03-31") else rep(FALSE,nrow(x))
  good_price <- is.finite(x[[basis]]) & x[[basis]] > 0
  good <- good_price & !omitted
  d <- x[good, ]; n <- nrow(d)
  total <- round(as.numeric(end - start) / 365.25 * 4) + 1L
  if(exclude) total <- total - sum(omitted)
  span <- if (n > 1) as.numeric(max(d$date) - min(d$date)) / 365.25 else 0
  result <- data.frame(first = if(n) as.character(min(d$date)) else NA_character_,
    last = if(n) as.character(max(d$date)) else NA_character_, n = n, excluded_quarters=sum(omitted),
    coverage = n / max(1,total), latest = if(any(good_price)) tail(x[[basis]][good_price],1) else NA_real_,
    annual_growth = NA_real_, annual_dkk_change=NA_real_, percentage_reference=NA_real_,
    lower = NA_real_, upper = NA_real_, r_squared = NA_real_, log_r_squared=NA_real_, endpoint_cagr = NA_real_,
    status = "Insufficient history")
  grid <- x[c("date")]; grid$observed <- x[[basis]]; grid$observed[!good_price] <- NA_real_; grid$fitted <- NA_real_
  if(n < 20 || span < 5 || (ranked && result$coverage < .8)) return(list(summary=result, fitted=grid))
  d$years <- as.numeric(d$date - min(d$date)) / 365.25
  d$response <- if(model=="Exponential") log(d[[basis]]) else d[[basis]]
  fit <- stats::lm(response ~ years, data=d)
  # Bartlett HAC uses actual quarter distances, retaining excluded calendar gaps.
  X <- model.matrix(fit); U <- X * as.numeric(residuals(fit)); meat <- crossprod(U)
  q <- as.integer(format(d$date,"%Y"))*4L + (as.integer(format(d$date,"%m"))-1L)%/%3L
  lag <- floor(4 * (n / 100)^(2/9))
  if(lag > 0) for(k in seq_len(lag)) {
    j <- match(q-k, q); i <- which(!is.na(j))
    if(length(i)) {v <- crossprod(U[i,,drop=FALSE],U[j[i],,drop=FALSE]); meat <- meat + (1-k/(lag+1))*(v+t(v))}
  }
  bread <- solve(crossprod(X)); covariance <- bread %*% meat %*% bread * n/(n-2)
  a <- unname(coef(fit)[1]); b <- unname(coef(fit)[2]); critical <- qnorm(.975)
  prediction <- predict(fit,newdata=data.frame(years=as.numeric(grid$date-min(d$date))/365.25))
  if(model=="Exponential") {
    se <- sqrt(max(0,covariance[2,2]))
    result$annual_growth <- 100*expm1(b)
    result$lower <- 100*expm1(b-critical*se); result$upper <- 100*expm1(b+critical*se)
    result$log_r_squared <- summary(fit)$r.squared
    grid$fitted <- exp(prediction)
  } else {
    result$annual_dkk_change <- b; result$percentage_reference <- a
    if(a > 0) {
      result$annual_growth <- 100*b/a
      gradient <- c(-100*b/a^2,100/a)
      se <- sqrt(max(0,drop(t(gradient)%*%covariance%*%gradient)))
      result$lower <- result$annual_growth-critical*se; result$upper <- result$annual_growth+critical*se
    }
    grid$fitted <- as.numeric(prediction)
  }
  fitted_observed <- grid$fitted[good]
  sst <- sum((d[[basis]]-mean(d[[basis]]))^2)
  result$r_squared <- if(sst>0) 1-sum((d[[basis]]-fitted_observed)^2)/sst else NA_real_
  result$endpoint_cagr <- 100*expm1(log(tail(d[[basis]],1)/d[[basis]][1])/span)
  result$status <- "Estimated"
  list(summary=result, fitted=grid)
}

housing_analysis <- function(data) {
  if (inherits(data, "research_unavailable")) return(NULL)
  x <- data$observations
  end <- max(x$date); full <- min(x$date)
  windows <- list("Full history"=full,"Full history excluding May 2020–Jan 2023"=full,"Since 2014"=as.Date("2014-03-31"),
    "Last 10 years"=as.Date(paste0(as.integer(format(end,"%Y"))-10,format(end,"-%m-%d"))))
  summaries <- list(); traces <- list(); k <- 0L
  groups <- split(x, interaction(x$region,x$postcode,x$property,drop=TRUE))
  for(g in groups) for(basis in c("nominal","real")) for(window in names(windows)) for(model in c("Exponential","Linear")) {
    k <- k+1L
    fit <- housing_fit(g,basis,windows[[window]],end,ranked=window %in% c("Since 2014","Last 10 years"),
      model=model,exclude=startsWith(window,"Full history excluding"))
    identity <- data.frame(region=g$region[1],postcode=g$postcode[1],label=g$postcode_label[1],
      property=g$property[1],basis=basis,window=window,model=model,cross_boundary=g$cross_boundary[1])
    summaries[[k]] <- cbind(identity,fit$summary)
    if(!is.null(fit$fitted))traces[[k]] <- cbind(identity,fit$fitted)
  }
  list(summary=do.call(rbind,summaries),traces=do.call(rbind,traces),base_date=data$base_date)
}

housing_explorer <- function(analysis) {
  # htmlwidgets renders locally in VS Code and embeds into the static Quarto book.
  s <- analysis$summary; t <- analysis$traces
  groups <- split(t, interaction(t$region,t$postcode,t$property,t$basis,t$window,t$model,drop=TRUE))
  payload <- lapply(groups, function(g) c(as.list(g[1,c("region","postcode","label","property","basis","window","model")]),
    list(date=as.character(g$date),observed=g$observed,fitted=g$fitted)))
  payload <- unname(payload)
  widget <- plotly::plot_ly(x=as.Date(character()),y=numeric(),type="scatter",mode="lines")
  widget <- htmlwidgets::onRender(widget, 'function(el,x,data) {
    var root=el.parentNode, bar=document.createElement("div");
    bar.style="display:flex;flex-wrap:wrap;gap:12px;margin:12px 0"; root.insertBefore(bar,el);
    var controls={}, rows=JSON.parse(data.summary), traces=JSON.parse(data.traces);
    function select(key,label,values) {var l=document.createElement("label");l.textContent=label+" ";
      l.style="display:flex;flex-wrap:wrap;gap:4px;max-width:100%";
      var s=document.createElement("select");s.style.maxWidth="100%";s.setAttribute("aria-label",label);
      values.forEach(function(v){var o=document.createElement("option");o.value=v;o.textContent=v;s.appendChild(o);});l.appendChild(s);
      bar.appendChild(l);controls[key]=s;s.onchange=draw;return s;}
    select("region","Area",Array.from(new Set(rows.map(r=>r.region))));
    select("postcode","Postcode",[]);select("property","Property",Array.from(new Set(rows.map(r=>r.property))));
    select("basis","Prices",["nominal","real"]);select("window","Period",["Full history","Full history excluding May 2020–Jan 2023","Since 2014","Last 10 years"]);
    select("model","Model",["Exponential","Linear"]);
    function draw(){var region=controls.region.value, ps=controls.postcode, old=ps.value;
      var codes=Array.from(new Set(rows.filter(r=>r.region===region).map(r=>r.label)));
      if(Array.from(ps.options).map(o=>o.value).join()!==codes.join()) {ps.innerHTML="";codes.forEach(v=>ps.add(new Option(v,v)));if(codes.includes(old))ps.value=old;
        controls.property.value=region==="Copenhagen"?"Ejerlejlighed":"Parcel-/rækkehus";}
      var match=r=>r.region===region&&r.label===ps.value&&r.property===controls.property.value&&r.basis===controls.basis.value&&r.window===controls.window.value&&r.model===controls.model.value;
      var ss=rows.find(match), tt=traces.find(match)||{date:[],observed:[],fitted:[]};
      Plotly.react(el,[{x:tt.date,y:tt.observed,name:"Observed prices",mode:"lines",connectgaps:false},
        {x:tt.date,y:tt.fitted,name:"Fitted "+controls.model.value.toLowerCase()+" trend",mode:"lines",line:{dash:"dash"}}],
        {title:{text:ss&&ss.status==="Estimated"?ps.value+" · "+(ss.annual_growth==null?"percentage undefined":ss.annual_growth.toFixed(2)+"% per year"):"Insufficient history for this selection"},
        shapes:controls.window.value.startsWith("Full history excluding")?[{type:"rect",xref:"x",yref:"paper",x0:"2020-04-01",x1:"2023-04-01",y0:0,y1:1,fillcolor:"#dba55a",opacity:.15,line:{width:0},layer:"below"}]:[],
        paper_bgcolor:"#121a2e",plot_bgcolor:"#17223a",font:{color:"#d9e2f1"},margin:{t:90},
        xaxis:{type:"date"},yaxis:{title:controls.basis.value==="real"?"DKK/m² · constant purchasing power":"DKK/m²"},legend:{orientation:"h",y:-.25}}, {responsive:true});}
    draw();
  }',data=list(summary=as.character(jsonlite::toJSON(s,dataframe="rows",na="null")),
    traces=as.character(jsonlite::toJSON(payload,auto_unbox=TRUE,na="null"))))
  widget
}
