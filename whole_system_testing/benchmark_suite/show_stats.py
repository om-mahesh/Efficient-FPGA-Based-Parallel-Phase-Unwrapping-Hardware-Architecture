
import pandas as pd
import numpy as np
import os

CSV_FILE = "benchmark_results/benchmark_results.csv"

def main():
    if not os.path.exists(CSV_FILE):
        print(f"Error: {CSV_FILE} not found. Did you run the benchmark?")
        return

    df = pd.read_csv(CSV_FILE)
    
    print("="*60)
    print(f"BENCHMARK RESULTS (N={len(df)})")
    print("="*60)
    
    # 1. Global Stats
    metrics = ["mae_phi", "rmse_phi", "mae_gamma", "mae_wrapped", "cycles"]
    print("\n[GLOBAL STATISTICS]")
    print(f"{'Metric':<15} | {'Mean':<10} | {'Median':<10} | {'P95':<10} | {'Max':<10}")
    print("-" * 65)
    for m in metrics:
        if m not in df.columns: continue
        d = df[m]
        print(f"{m:<15} | {d.mean():<10.4f} | {d.median():<10.4f} | {d.quantile(0.95):<10.4f} | {d.max():<10.4f}")
        
    # 2. By Type
    print("\n[STATISTICS BY TYPE]")
    print(f"{'Type':<15} | {'Count':<5} | {'MAE Phi':<10} | {'RMSE Phi':<10} | {'Cycles':<10}")
    print("-" * 65)
    
    # Group and aggregate
    grouped = df.groupby("type")[["mae_phi", "rmse_phi", "cycles"]].agg(['mean', 'count'])
    # grouped columns will be MultiIndex
    
    # Reset index to iterate
    # We can iterate through groups
    for name, group in df.groupby("type"):
        count = len(group)
        mae = group["mae_phi"].mean()
        rmse = group["rmse_phi"].mean()
        cyc = group["cycles"].mean()
        print(f"{name:<15} | {count:<5} | {mae:<10.4f} | {rmse:<10.4f} | {cyc:<10.0f}")

    print("="*60)

if __name__ == "__main__":
    main()
