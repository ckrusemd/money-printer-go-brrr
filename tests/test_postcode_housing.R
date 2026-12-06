source("scripts/book_runtime.R")
source("scripts/analysis/postcode_housing.R")
d <- seq(as.Date("2000-01-01"),by="quarter",length.out=100)
d <- research_period_end(d,"quarterly")
x <- data.frame(date=d,nominal=10000*exp(.03*as.numeric(d-min(d))/365.25))
f <- housing_fit(x)
stopifnot(abs(f$summary$annual_growth-100*expm1(.03))<1e-8,
  f$summary$n==100,abs(f$summary$endpoint_cagr-100*expm1(.03))<1e-8)
x$nominal[c(3,8,12)] <- NA_real_
f <- housing_fit(x)
stopifnot(f$summary$n==97,sum(is.na(f$fitted$observed))==3,
  abs(f$summary$annual_growth-100*expm1(.03))<1e-8)
stopifnot(housing_fit(x[1:19,])$summary$status=="Insufficient history")
x$nominal[1:30]<-NA_real_
stopifnot(housing_fit(x,ranked=TRUE)$summary$status=="Insufficient history")
x$real<-x$nominal/exp(.01*as.numeric(d-min(d))/365.25)
stopifnot(abs(housing_fit(x,"real")$summary$annual_growth-100*expm1(.02))<1e-8)
m <- read.csv("scripts/config/housing_postcodes.csv",colClasses="character")
stopifnot(all(c("Copenhagen","North Zealand","Aarhus","Aalborg","Odense")%in%m$region),
  !anyDuplicated(paste(m$postcode,m$region)),all(c("1000","1500","1800","3000","8000","9000","5000")%in%m$postcode))
cat("Postcode trend fixtures passed\n")
fake <- data.frame(postnumre=c("1000-1499 Kbh.K.","1000-1499 Kbh.K."),
 ejendomskategori="Ejerlejlighed",tid=c("2020K1","2020K2"),check.names=FALSE)
fake[["priser på realiserede handler"]]<-"Realiseret handelspris";fake$values<-c(12345,NA)
z<-housing_px(fake,"priser på realiserede handler","nominal")
stopifnot(z$postcode[1]=="1000",z$date[1]==as.Date("2020-03-31"),is.na(z$nominal[2]))
original_rkr <- research_rkr; sizes <- integer()
.book_runtime <- new.env(); .book_runtime$mode <- "replay"
research_rkr <- function(table,selection) {
 sizes <<- c(sizes,length(selection$var1))
 list(data=data.frame(code=selection$var1),metadata=list(source=table))
}
combined <- housing_download("BM011",list(var1=as.character(1:32),var2="1",var3="REAL"))
stopifnot(identical(sizes,c(15L,15L,2L)),nrow(combined$data)==32L)
research_rkr <- original_rkr
if(requireNamespace("sandwich",quietly=TRUE)) {
 set.seed(17)
 z<-data.frame(date=d,nominal=10000*exp(.03*as.numeric(d-min(d))/365.25+stats::rnorm(length(d),sd=.06)))
 fit<-housing_fit(z)
 model<-lm(log(nominal)~I(as.numeric(date-min(date))/365.25),data=z)
 se<-sqrt(sandwich::NeweyWest(model,lag=floor(4*(nrow(z)/100)^(2/9)),prewhite=FALSE,adjust=TRUE)[2,2])
 expected<-100*expm1(coef(model)[2]+qnorm(.975)*se)
 stopifnot(abs(fit$summary$upper-expected)<1e-8)
}
x$nominal[40]<-0
stopifnot(is.na(housing_fit(x)$fitted$observed[40]))
# Exclusion preserves actual calendar elapsed time, not compressed row numbers.
z<-data.frame(date=d,nominal=10000*exp(.03*as.numeric(d-min(d))/365.25))
a<-housing_fit(z,exclude=TRUE)
stopifnot(a$summary$excluded_quarters==12L,a$summary$n==88L,
 abs(a$summary$annual_growth-100*expm1(.03))<1e-8)
z$nominal<-10000+500*as.numeric(d-min(d))/365.25
for(exclude in c(FALSE,TRUE)) {
 a<-housing_fit(z,model="Linear",exclude=exclude)
 stopifnot(abs(a$summary$annual_dkk_change-500)<1e-8,
  abs(a$summary$annual_growth-5)<1e-8,abs(a$summary$r_squared-1)<1e-8)
}
# Distorting the excluded quarters must change neither coefficient nor growth.
mask<-z$date>=as.Date("2020-06-30") & z$date<=as.Date("2023-03-31")
z$nominal[mask]<-z$nominal[mask]*4
stopifnot(abs(housing_fit(z,model="Linear",exclude=TRUE)$summary$annual_growth-5)<1e-8,
 abs(housing_fit(z,model="Linear")$summary$annual_growth-5)>.1)
# An unavailable diagnostic cannot drop valid prices or invent zero counts.
unavailable<-research_optional("simulated counts outage",function()stop("offline"))
counts<-housing_sales_table(unavailable)
prices<-data.frame(postcode="2100",property="Ejerlejlighed",date=as.Date("2026-06-30"),nominal=70000)
joined<-merge(prices,counts,by=c("postcode","property","date"),all.x=TRUE)
stopifnot(nrow(joined)==1L,joined$nominal==70000,is.na(joined$sales))

# One unavailable export must leave every successful postcode batch intact.
research_rkr <- function(table, selection) {
  if ("16" %in% selection$var1) stop("Simulated BM011 timeout")
  list(data = data.frame(code = selection$var1), metadata = list(source = table))
}
selection <- list(var1 = as.character(1:32), var2 = "1", var3 = "REAL")
partial <- suppressMessages(housing_download("BM011", selection))
stopifnot(identical(partial$data$code, as.character(c(1:15, 31:32))),
          identical(partial$missing_postcodes, as.character(16:30)))
research_rkr <- function(table, selection) stop("Simulated BM011 outage")
absent <- suppressMessages(housing_data())
stopifnot(inherits(absent, "research_unavailable"), is.null(housing_analysis(absent)))
research_rkr <- original_rkr
