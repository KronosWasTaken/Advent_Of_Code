# Advent of Code Solutions

Personal implementations of the [Advent of Code](https://adventofcode.com/) challenges, focusing on performance and minimalism.

## Repository Structure

The solutions are organized by year, primarily utilizing **Zig** for high-performance execution.

| Year | Primary Language | Directory |
| :--- | :--- | :--- |
| 2015 | Zig | `2015_Zig/` |
| 2016 | Zig | `2016_Zig/` |
| 2017 | Zig | `2017_Zig/` |
| 2018 | Zig | `2018_Zig/` |
| 2019 | Zig | `2019_Zig/` |
| 2020 | Zig | `2020_Zig/` |
| 2021 | Zig | `2021_Zig/` |
| 2022 | Zig | `2022_Zig/` |
| 2023 | Zig | `2023_Zig/` |
| 2024 | Zig | `2024_Zig/` |
| 2025 | Zig | `2025_Zig/` |
| 2026 | Zig | `2026_Zig/` |

---

## Performance Metrics

The following table summarizes total execution times for all 25 days of each year. Detailed benchmarks for individual days are available in the `benchmark.md` files within each directory.

| Year | Execution Time (Total) | Benchmark Documentation |
| :--- | :--- | :--- |
| 2015 | 0.94 ms | [2015_Zig/benchmark.md](2015_Zig/benchmark.md) |
| 2016 | 137.77 ms | [2016_Zig/benchmark.md](2016_Zig/benchmark.md) |
| 2017 | 106.38 ms | [2017_Zig/benchmark.md](2017_Zig/benchmark.md) |
| 2018 | 92.09 ms | [2018_Zig/benchmark.md](2018_Zig/benchmark.md) |
| 2019 | 39.23 ms | [2019_Zig/benchmark.md](2019_Zig/benchmark.md) |
| 2020 | 365.29 ms | [2020_Zig/benchmark.md](2020_Zig/benchmark.md) |
| 2021 | 17.82 ms | [2021_Zig/benchmark.md](2021_Zig/benchmark.md) |
| 2022 | 14.99 ms | [2022_Zig/benchmark.md](2022_Zig/benchmark.md) |
| 2023 | 11.22 ms | [2023_Zig/benchmark.md](2023_Zig/benchmark.md) |
| 2024 | 10.02 ms | [2024_Zig/benchmark.md](2024_Zig/benchmark.md) |
| 2025 | 2.85 ms | [2025_Zig/benchmark.md](2025_Zig/benchmark.md) |
| 2026 | 0.25 ms | [2026_Zig/benchmark.md](2026_Zig/benchmark.md) |
| **Total** | **798.85 ms (0.80 s)** | |

---

## Benchmark Environment

Benchmarks for 2015-2025 were collected on the following system. Each day's time is the best of 100 full passes.

- OS: CachyOS, Linux 7.3.0-4-cachyos
- CPU: AMD Ryzen 5 6600H with Radeon Graphics (12 threads)
- Laptop: Lenovo IdeaPad Gaming 3 15ARH7 (82SB)
- GPU: NVIDIA GeForce RTX 3050 Laptop GPU (4 GB VRAM, driver 615.78.08)
- GPU clock for the Day 04 GPU benchmark: locked at 2175 MHz with a +200 MHz core offset (set with `nvidia-settings`)
- CPU governor: `performance`
- RAM: 16 GB (14 GiB visible to Linux)
- Storage: Kingston SNV2S1000G NVMe SSD (1 TB), PCIe SSD (512 GB)
- Zig: 0.15.2

---

## Build and Execution Guide

### Zig Solutions
These solutions (2015-2026) were built with Zig `0.15.2`.

To compile and execute a Zig-based solution, navigate to the day's directory and run:

```bash
# Compile with ReleaseFast optimization (-mcpu=native enables AVX2, which many solutions use)
# -lc is required for days that use std.heap.c_allocator
zig build-exe dayXX.zig -O ReleaseFast -mcpu=native -lc -fstrip

# Execute the binary
./dayXX.exe
```
### Linking libc
Days that use `std.heap.c_allocator` need libc, so every build needs `-lc`. These days are faster with it than with the default `std.heap.page_allocator` on Linux: 2017 Day 03, 2017 Day 04, 2017 Day 07, 2017 Day 08, 2017 Day 13, 2017 Day 20, 2017 Day 21, 2018 Day 05, 2018 Day 10, 2018 Day 21, 2019 Day 20, 2020 Day 08, 2020 Day 09, 2021 Day 03, 2021 Day 05, 2021 Day 09, 2021 Day 12, 2021 Day 13, 2021 Day 16, 2021 Day 17, 2021 Day 19, 2021 Day 24, 2021 Day 25, 2022 Day 05, 2022 Day 10, 2022 Day 12, 2022 Day 14, 2022 Day 15, 2022 Day 16, 2022 Day 21, 2022 Day 22, 2022 Day 24, 2022 Day 25, 2023 Day 04, 2023 Day 05, 2023 Day 06, 2023 Day 07, 2023 Day 13, 2023 Day 15, 2023 Day 19, 2023 Day 20, 2023 Day 23, 2023 Day 24, 2024 Day 08, 2024 Day 09, 2024 Day 11, 2024 Day 13, 2024 Day 17, 2024 Day 18, 2024 Day 21, 2024 Day 23, 2024 Day 25, 2025 Day 04, 2025 Day 05, 2025 Day 06, 2025 Day 07, 2025 Day 08, 2025 Day 09, 2025 Day 10, 2025 Day 11.

The benchmark scripts already pass `-lc`. 2022 Day 20 is excluded because its `c_allocator` build crashes, so it keeps `page_allocator`.

### Day 04 (GPU)
Day 04 runs on an NVIDIA GPU (Windows, with the NVIDIA driver installed; no CUDA Toolkit needed), with CPU threads (`day04_cpu_assist.zig`) taking the top 5% of the search. Rebuild the PTX for your GPU first, then build and run:

```bash
zig build-obj -target nvptx64-cuda -mcpu=sm_86 -O ReleaseFast -fno-emit-bin -femit-asm=day04_gpu_kernel.ptx day04_gpu_kernel.zig
zig build-exe -O ReleaseFast -mcpu=native -lc -fstrip day04.zig --name day04
./day04.exe
```

Use `-mcpu=sm_86` for RTX 30-series, `sm_89` for RTX 40-series, and `sm_120` for RTX 50-series.
