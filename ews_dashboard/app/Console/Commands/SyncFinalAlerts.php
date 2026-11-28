<?php

namespace App\Console\Commands;

use App\Models\EwsRecord;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Http;

#[Signature('app:sync-final-alerts')]
#[Description('Sync final_alert and scaled narrative metrics via FastAPI batch endpoint (with precalculated JSON fallback)')]
class SyncFinalAlerts extends Command
{
    /**
     * Execute the console command.
     */
    public function handle(): int
    {
        $records = EwsRecord::all();
        $total = $records->count();
        $this->info("Found {$total} records to sync.");
        if ($total === 0) {
            return self::SUCCESS;
        }

        $fastapiUrl = rtrim(config('services.fastapi.url', 'http://host.docker.internal:8000'), '/');
        $successCount = 0;

        // Try fast batch sync via FastAPI first
        $apiOk = false;
        try {
            $health = Http::timeout(3)->get($fastapiUrl . '/');
            $apiOk = $health->successful();
        } catch (\Exception $e) {
            $apiOk = false;
        }

        if ($apiOk) {
            foreach ($records->chunk(200) as $chunk) {
                $payloads = $chunk->map(function (EwsRecord $record) {
                    return [
                        'kode' => $record->kode,
                        'year' => (int) $record->tahun,
                        'dsri' => (double) ($record->dsri ?? 1.0),
                        'gmi' => (double) ($record->gmi ?? 1.0),
                        'aqi' => (double) ($record->aqi ?? 1.0),
                        'sgi' => (double) ($record->sgi ?? 1.0),
                        'lvgi' => (double) ($record->lvgi ?? 1.0),
                        'tata' => (double) ($record->tata ?? 0.0),
                        'sgai' => (double) ($record->sgai ?? 1.0),
                        'revenue_growth' => (double) ($record->revenue_growth ?? 0.0),
                        'asset_growth' => (double) ($record->asset_growth ?? 0.0),
                        'net_income_growth_assets' => (double) ($record->net_income_growth_assets ?? 0.0),
                        'cfo_to_net_income' => (double) ($record->cfo_to_net_income ?? 0.0),
                        'sentiment' => (double) ($record->sentiment ?? 0.0),
                        'risk_words' => (double) ($record->risk_words ?? 0.0),
                        'readability' => (double) ($record->readability ?? 0.0),
                        'text_length' => (double) ($record->text_length ?? 0.0),
                        'anomaly_score_05' => (double) ($record->anomaly_score_05 ?? 0.0),
                    ];
                })->values()->all();

                $response = Http::timeout(30)->post($fastapiUrl . '/predict-batch', $payloads);
                if (!$response->successful()) {
                    $this->error("Batch prediction failed: " . $response->body());
                    continue;
                }

                $results = $response->json('results') ?? [];
                foreach ($chunk->values() as $idx => $record) {
                    $res = $results[$idx] ?? null;
                    if (!$res) {
                        continue;
                    }

                    $probB = ($res['model_b']['fraud_probability'] ?? 0) * 100;
                    $probA = ($res['model_a']['fraud_probability'] ?? 0) * 100;
                    $weakScore = $record->weak_score ?? 0;
                    $maxProb = max($probB, $probA);

                    if ($maxProb >= 75 || $weakScore >= 4) {
                        $finalAlert = 'High';
                    } else {
                        $finalAlert = $record->combined_fraud_status;
                    }

                    $updates = ['final_alert' => $finalAlert];
                    if (isset($res['scores'])) {
                        $updates['sentiment_scaled'] = $res['scores']['sentiment_scaled'] ?? null;
                        $updates['risk_words_scaled'] = $res['scores']['risk_words_scaled'] ?? null;
                        $updates['readability_scaled'] = $res['scores']['readability_scaled'] ?? null;
                    }
                    EwsRecord::whereKey($record->id)->update($updates);
                    $successCount++;
                }
            }

            $this->info("Successfully synced {$successCount} of {$total} records via FastAPI /predict-batch.");
            return self::SUCCESS;
        }

        // Offline fallback: precalculated_final_alerts.json + DB min-max scaled narratives
        $this->warn("FastAPI offline at {$fastapiUrl}. Falling back to precalculated_final_alerts.json.");
        $candidates = [
            database_path('seeders/precalculated_final_alerts.json'),
            base_path('../Dashboard_EWS/precalculated_final_alerts.json'),
        ];
        $jsonPath = collect($candidates)->first(fn ($p) => file_exists($p));
        $alertMap = [];
        if ($jsonPath) {
            foreach (json_decode(file_get_contents($jsonPath), true) ?? [] as $item) {
                $alertMap[($item['kode'] ?? '') . '|' . ($item['tahun'] ?? '')] = $item['final_alert'] ?? null;
            }
        }

        $sMin = (float) ($records->min('sentiment') ?? -1.0);
        $sMax = (float) ($records->max('sentiment') ?? 1.0);
        $rwMin = (float) ($records->min('risk_words') ?? 0.0);
        $rwMax = (float) ($records->max('risk_words') ?? 1500.0);
        $rMin = (float) ($records->min('readability') ?? 0.0);
        $rMax = (float) ($records->max('readability') ?? 100.0);

        foreach ($records as $record) {
            $key = $record->kode . '|' . $record->tahun;
            $finalAlert = $alertMap[$key] ?? (($record->weak_score ?? 0) >= 4 ? 'High' : $record->combined_fraud_status);

            $sScaled = ($sMax - $sMin) > 0 ? (($sMax - (float) ($record->sentiment ?? 0)) / ($sMax - $sMin)) * 100.0 : 0.0;
            $rwScaled = ($rwMax - $rwMin) > 0 ? (((float) ($record->risk_words ?? 0) - $rwMin) / ($rwMax - $rwMin)) * 100.0 : 0.0;
            $rScaled = ($rMax - $rMin) > 0 ? (((float) ($record->readability ?? 0) - $rMin) / ($rMax - $rMin)) * 100.0 : 0.0;

            EwsRecord::whereKey($record->id)->update([
                'final_alert' => $finalAlert,
                'sentiment_scaled' => max(0.0, min(100.0, $sScaled)),
                'risk_words_scaled' => max(0.0, min(100.0, $rwScaled)),
                'readability_scaled' => max(0.0, min(100.0, $rScaled)),
            ]);
            $successCount++;
        }

        $this->info("Offline synced {$successCount} of {$total} records.");
        return self::SUCCESS;
    }
}
