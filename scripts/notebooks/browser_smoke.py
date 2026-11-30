"""Browser acceptance for actual R widget output from scripts.notebooks.smoke.

Run with Playwright installed: python -m scripts.notebooks.browser_smoke OUTPUT_DIR
"""
import argparse
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread


def validate(directory):
    from playwright.sync_api import sync_playwright, expect
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=str(directory)))
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with sync_playwright() as p:
            browser = p.chromium.launch()
            context = browser.new_context()
            base = f"http://127.0.0.1:{server.server_port}"
            context.route("**/*", lambda route: route.continue_()
                          if route.request.url.startswith(base + "/") else route.abort())
            page = context.new_page()
            errors = []
            page.on("pageerror", lambda error: errors.append(str(error)))
            page.goto(base + "/index.html")
            frames = page.locator("iframe[srcdoc]")
            assert frames.count() == 5, "Expected DT, market chart, network and two mortgage charts"
            table = frames.nth(0).content_frame
            table.locator("table.dataTable").wait_for()
            search = table.locator('input[type="search"]')
            search.fill("B")
            expect(table.locator("tbody tr")).to_have_count(1)
            expect(table.locator("tbody")).to_contain_text("B")
            search.fill("")
            expect(table.locator("tbody tr")).to_have_count(2)
            value_header = table.locator("thead th").filter(has_text="value")
            value_header.click()
            expect(value_header).to_have_attribute("aria-sort", "ascending")
            value_header.click()
            expect(value_header).to_have_attribute("aria-sort", "descending")
            expect(table.locator("tbody tr").first).to_contain_text("B")
            plot = frames.nth(1).content_frame
            plot.locator(".js-plotly-plot .main-svg").first.wait_for()
            assert plot.locator(".js-plotly-plot").evaluate("el => el._fullLayout.xaxis.rangeslider.visible")
            selector = plot.locator(".js-plotly-plot").evaluate("""el => {
                const s = el._fullLayout.xaxis.rangeselector;
                return s ? {buttons: s.buttons.map(b => b.label), bgcolor: s.bgcolor,
                            fontColor: s.font.color} : null;
            }""")
            assert selector is not None and len(selector["buttons"]) == 1, "Date control was lost during theming"
            assert selector["bgcolor"] == "#20314e" and selector["fontColor"] == "#d9e2f1"
            before = plot.locator(".js-plotly-plot").evaluate("el => el._fullLayout.xaxis.range.slice()")
            plot.locator('[data-title="Zoom in"]').click()
            after = plot.locator(".js-plotly-plot").evaluate("el => el._fullLayout.xaxis.range.slice()")
            assert before != after, "Plotly zoom did not change the axis range"
            graph = frames.nth(2).content_frame
            graph.locator("canvas").wait_for()
            for i in (3, 4):
                frames.nth(i).scroll_into_view_if_needed()
                mortgage = frames.nth(i).content_frame
                widget = mortgage.locator(".js-plotly-plot")
                mortgage.locator(".main-svg").first.wait_for()
                assert widget.evaluate("el => el.data.length") == 8
                before = widget.evaluate("el => el._fullLayout.xaxis.range.slice()")
                mortgage.locator(".rangeselector").get_by_text("1 år", exact=True).click()
                assert before != widget.evaluate("el => el._fullLayout.xaxis.range.slice()")
                legend = mortgage.locator(".legend .traces").first
                legend.click()
                page.wait_for_timeout(400)  # Plotly distinguishes single and double clicks.
                assert widget.evaluate("el => el.data[0].visible") == "legendonly"
                legend.click()
                page.wait_for_timeout(400)
                assert widget.evaluate("el => el.data[0].visible") is True
            # A bottom-anchored legend can hide beneath the range slider. Check
            # the actual SVG positions at desktop and narrow phone widths.
            for width in (1280, 390):
                page.set_viewport_size({"width": width, "height": 900})
                page.wait_for_timeout(400)
                for i in (3, 4):
                    frames.nth(i).scroll_into_view_if_needed()
                    widget = frames.nth(i).content_frame.locator(".js-plotly-plot")
                    assert widget.evaluate("""el => {
                        const legend = el.querySelector('.legend').getBoundingClientRect();
                        const slider = el.querySelector('.rangeslider-container').getBoundingClientRect();
                        return legend.top >= slider.bottom && legend.bottom <= innerHeight + 1 &&
                               el._fullLayout.yaxis._length > 150;
                    }"""), "Mortgage legend overlaps controls or leaves the frame"
            # Frame documents must carry the theme themselves, including on Pages.
            for frame in (table, plot, graph):
                assert frame.locator("body").evaluate("el => getComputedStyle(el).backgroundColor") == "rgb(11, 16, 32)"
            assert plot.locator(".js-plotly-plot").evaluate("el => el._fullLayout.paper_bgcolor") == "#121a2e"
            assert not errors, errors
            browser.close()
    finally:
        server.shutdown()
        server.server_close()
    print("Browser acceptance passed: DT filtering, Plotly zoom, network canvas and mortgage controls at two widths")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    validate(parser.parse_args().directory.resolve())
