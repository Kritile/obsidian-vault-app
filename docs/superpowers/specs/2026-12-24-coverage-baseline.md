# CI coverage baseline
Normal Flutter CI records actual LCOV line coverage for app code and reports total and subsystems. Merge duplicate line records by source+line, exclude generated and dependency/test files, include uncovered files for focus. Save lcov and Markdown artifact; no arbitrary threshold until baseline reviewed. Bootstrap with standard-library Python tests. Release workflow remains independent.

## Regression floors (added after baseline improvement)

CI checks 65% total and 80% core for executable lines represented by LCOV. Exact ratios, not rounded labels, determine success. The report remains visible on threshold failure. These are regression guardrails below the measured 67.1% total / 82.7% core snapshot, not claims about complete behavioral or uninstrumented-source coverage. Local command without thresholds still reports only.
