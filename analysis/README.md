# Results analysis

Install the declared analysis dependencies and point each command at the root
containing `results/<runtime>/<scenario>/run_<id>/`:

```sh
python3 -m pip install -r analysis/requirements.txt
python3 analysis/aggregate.py --input results
python3 analysis/stats.py --input results
python3 analysis/plots.py --input results
```

Each run is accepted only when `summary.json`, `requests.csv`, `events.jsonl`,
`resources.csv`, and `environment.json` are present and readable. Incomplete
runs are reported and skipped. Tables are written to `analysis/tables/` as CSV,
Markdown, and LaTeX `booktabs`; figures are written to `analysis/figures/` as
300-DPI PNG and vector PDF.

The confidence intervals are two-sided 95% Student-t intervals. Kruskal-Wallis
and pairwise two-sided Mann-Whitney U tests use independent samples; U is not a
paired test. Comparisons with insufficient observations report an undefined
p-value rather than failing the pipeline.
