function (el, widget, payload) {
  const data = JSON.parse(payload);
  const controls = document.createElement("div");
  controls.style.cssText = "display:flex;flex-wrap:wrap;gap:.65rem;margin:.75rem 0";
  el.parentNode.insertBefore(controls, el);
  const colors = ["#6bbbf7", "#f7ba6b", "#9ee2a5"];

  function addFilter(label, onChange) {
    const field = document.createElement("label");
    field.style.cssText = "display:flex;flex-direction:column;max-width:100%;gap:.2rem";
    field.append(document.createTextNode(label));
    const input = document.createElement("select");
    input.style.maxWidth = "100%";
    input.setAttribute("aria-label", label);
    input.addEventListener("change", onChange);
    field.append(input);
    controls.append(field);
    return input;
  }

  function options(input, values) {
    const previous = input.value;
    input.replaceChildren(...values.map(([value, name]) => new Option(name, value)));
    if (values.some(([value]) => value === previous)) input.value = previous;
    input.parentElement.hidden = values.length < 2;
    input.parentElement.style.display = values.length < 2 ? "none" : "flex";
  }

  function unique(rows, key, label = key) {
    return Array.from(new Map(rows.map(row => [row[key], row[label]])));
  }

  const table = addFilter("Finans Danmark table", refresh);
  const metric = addFilter("Measure", refresh);
  const region = addFilter("Postcode group", refresh);
  const area = addFilter("Area or postcode", refresh);
  const property = addFilter("Property category", refresh);
  const loan = addFilter("Loan type", refresh);

  options(table, data.tables.map(row => [row.Table, row.Table + " · " + row.Topic]));

  function refresh() {
    const rows = data.series.filter(row => row.table === table.value);
    options(metric, unique(rows, "metric_code", "metric"));
    const measured = rows.filter(row => row.metric_code === metric.value);
    const postcode = measured.some(row => row.regions.length);
    const regions = postcode ? [["", "All postcode groups"], ...data.regions.map(r => [r, r])] : [["", ""]];
    options(region, regions);
    const regional = measured.filter(row => !region.value || row.regions.includes(region.value));
    options(area, unique(regional, "area_code", "area"));
    const local = regional.filter(row => row.area_code === area.value);
    const properties = unique(local, "property_code", "property");
    const comparison = properties.length > 1 && /^(BM|UDB)/.test(table.value);
    options(property, comparison ? [["compare", "Compare houses and apartments"], ...properties] : properties);
    const selected = local.filter(row => property.value === "compare" || row.property_code === property.value);
    options(loan, unique(selected, "loan_code", "loan"));
    const shown = selected.filter(row => row.loan_code === loan.value);
    const status = data.tables.find(row => row.Table === table.value);
    const traces = shown.map((row, i) => ({
      x: row.date, y: row.value, name: row.property,
      type: "scatter", mode: "lines", connectgaps: false, line: {color: colors[i % colors.length]},
      hovertemplate: "%{x|%b %Y}<br>%{y:,.2f} " + row.unit + "<extra>%{fullData.name}</extra>"
    }));
    const first = shown[0];
    const label = first ? first.metric + " · " + first.area : status.Table + " · data unavailable";
    heading.textContent = label;
    summary.textContent = status.Status + (status["Latest valid period"]
      ? " · Latest valid table period " + status["Latest valid period"] : "");
    Plotly.react(el, traces, {
      paper_bgcolor: "#121a2e", plot_bgcolor: "#17223a", font: {color: "#d9e2f1"},
      margin: {t: 30, b: 85, l: 70, r: 20},
      xaxis: {type: "date", gridcolor: "#30405c"},
      yaxis: {title: {text: first ? first.unit : ""}, gridcolor: "#30405c", automargin: true},
      legend: {orientation: "h", y: -.22},
      annotations: shown.some(row => row.value.some(Number.isFinite)) ? [] : [{
        text: "No published observations for this selection", xref: "paper", yref: "paper",
        x: .5, y: .5, showarrow: false
      }]
    }, {responsive: true, displaylogo: false});
  }

  const heading = document.createElement("strong");
  el.parentNode.insertBefore(heading, el);
  const summary = document.createElement("p");
  summary.setAttribute("aria-live", "polite");
  el.parentNode.insertBefore(summary, el);
  refresh();
}
