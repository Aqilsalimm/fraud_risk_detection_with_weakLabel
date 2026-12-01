<?php

namespace Database\Seeders;

use App\Models\User;
use Illuminate\Database\Console\Seeds\WithoutModelEvents;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Hash;

class DatabaseSeeder extends Seeder
{
    use WithoutModelEvents;

    /**
     * Seed the application's database.
     */
    public function run(): void
    {
        // Create an admin user
        User::updateOrCreate(
            ['email' => 'admin@ews.com'],
            [
                'name' => 'Administrator EWS',
                'password' => Hash::make('password'),
            ]
        );

        // Load and run the EWS SQL data
        $sqlPath = database_path('seeders/ews_data.sql');
        if (file_exists($sqlPath)) {
            $this->command->info("Loading EWS data from SQL file...");
            $driver = DB::getDriverName();
            $sql = file_get_contents($sqlPath);

            if ($driver === 'sqlite') {
                $sql = preg_replace('/TRUNCATE\s+TABLE\s+`?ews_records`?\s*;/i', 'DELETE FROM ews_records;', $sql);
                $sql = str_replace('NOW()', 'CURRENT_TIMESTAMP', $sql);
                DB::transaction(function () use ($sql) {
                    DB::unprepared($sql);
                });
            } else {
                DB::unprepared($sql);
            }
            $this->command->info("EWS data successfully seeded!");

            $alertsJson = database_path('seeders/precalculated_final_alerts.json');
            if (file_exists($alertsJson)) {
                $this->command->info("Applying precalculated final_alert & scaled narrative scores...");
                $items = json_decode(file_get_contents($alertsJson), true) ?? [];
                DB::transaction(function () use ($items) {
                    foreach ($items as $item) {
                        if (!empty($item['kode']) && !empty($item['tahun']) && !empty($item['final_alert'])) {
                            DB::table('ews_records')
                                ->where('kode', $item['kode'])
                                ->where('tahun', $item['tahun'])
                                ->update(['final_alert' => $item['final_alert']]);
                        }
                    }
                });
                // Fill scaled narrative scores for seeded rows
                $sMin = (float) (DB::table('ews_records')->min('sentiment') ?? -1.0);
                $sMax = (float) (DB::table('ews_records')->max('sentiment') ?? 1.0);
                $rwMin = (float) (DB::table('ews_records')->min('risk_words') ?? 0.0);
                $rwMax = (float) (DB::table('ews_records')->max('risk_words') ?? 1500.0);
                $rMin = (float) (DB::table('ews_records')->min('readability') ?? 0.0);
                $rMax = (float) (DB::table('ews_records')->max('readability') ?? 100.0);
                $sSpan = max(1e-9, $sMax - $sMin);
                $rwSpan = max(1e-9, $rwMax - $rwMin);
                $rSpan = max(1e-9, $rMax - $rMin);

                $fnMin = $driver === 'sqlite' ? 'MIN' : 'LEAST';
                $fnMax = $driver === 'sqlite' ? 'MAX' : 'GREATEST';

                DB::statement("
                    UPDATE ews_records
                    SET
                        final_alert = COALESCE(final_alert, CASE WHEN COALESCE(weak_score, 0) >= 4 THEN 'High' ELSE combined_fraud_status END),
                        sentiment_scaled = {$fnMin}(100, {$fnMax}(0, ((? - COALESCE(sentiment, 0)) / ?) * 100)),
                        risk_words_scaled = {$fnMin}(100, {$fnMax}(0, ((COALESCE(risk_words, 0) - ?) / ?) * 100)),
                        readability_scaled = {$fnMin}(100, {$fnMax}(0, ((COALESCE(readability, 0) - ?) / ?) * 100))
                ", [$sMax, $sSpan, $rwMin, $rwSpan, $rMin, $rSpan]);
            }
        } else {
            $this->command->error("EWS SQL file not found at: " . $sqlPath);
        }
    }
}
