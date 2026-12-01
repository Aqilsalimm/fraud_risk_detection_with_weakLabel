import pandas as pd
import joblib
import os
import sqlite3
from sklearn.impute import SimpleImputer
from sklearn.preprocessing import RobustScaler
from sklearn.ensemble import IsolationForest


def load_reference_dataframe(current_dir: str, features: list[str]) -> pd.DataFrame:
    dataset_path = os.path.join(current_dir, "Final_EWS_Dataset.xlsx")
    if os.path.exists(dataset_path):
        print(f"Loading reference dataset from {dataset_path}...")
        return pd.read_excel(dataset_path)

    sqlite_path = os.path.abspath(
        os.path.join(current_dir, "..", "ews_dashboard", "database", "database.sqlite")
    )
    if os.path.exists(sqlite_path):
        print(f"Final_EWS_Dataset.xlsx not found; loading reference data from {sqlite_path}...")
        cols_sql = ", ".join(features)
        with sqlite3.connect(sqlite_path) as conn:
            df = pd.read_sql_query(f"SELECT {cols_sql} FROM ews_records", conn)
        if not df.empty:
            return df

    raise FileNotFoundError(
        f"Neither {dataset_path} nor populated {sqlite_path} was found!"
    )


def main():
    current_dir = os.path.dirname(os.path.abspath(__file__))

    features = [
        'dsri', 'gmi', 'aqi', 'sgi', 'lvgi', 'tata',
        'revenue_growth', 'asset_growth', 'net_income_growth_assets',
        'cfo_to_net_income'
    ]

    try:
        df = load_reference_dataframe(current_dir, features)
    except FileNotFoundError as exc:
        print(f"Error: {exc}")
        return
    
    print("Fitting Imputer...")
    imputer = SimpleImputer(strategy='median')
    X_imputed = imputer.fit_transform(df[features])
    
    print("Fitting RobustScaler...")
    scaler = RobustScaler()
    X_scaled = scaler.fit_transform(X_imputed)
    
    print("Fitting Isolation Forest (contamination=0.05)...")
    iso = IsolationForest(n_estimators=300, contamination=0.05, random_state=42)
    iso.fit(X_scaled)
    
    # Save joblib models
    joblib.dump(imputer, os.path.join(current_dir, 'imputer_anomaly.joblib'))
    joblib.dump(scaler, os.path.join(current_dir, 'scaler_anomaly.joblib'))
    joblib.dump(iso, os.path.join(current_dir, 'model_iso_05.joblib'))
    
    print("Anomaly reference models trained and saved successfully!")

if __name__ == "__main__":
    main()
