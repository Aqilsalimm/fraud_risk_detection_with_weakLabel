<?php

namespace App\Console\Commands;

use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('app:sync-final-alerts')]
#[Description('Command description')]
class SyncFinalAlerts extends Command
{
    /**
     * Execute the console command.
     */
    public function handle()
    {
        $records = \App\Models\EwsRecord::all();
        $this->info("Found " . $records->count() . " records to sync.");
        
        $fastapi_url = env('FASTAPI_API_URL', 'http://host.docker.internal:8000');
        $successCount = 0;
        
        foreach ($records as $record) {
            $payload = [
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
            
            try {
                $response = \Illuminate\Support\Facades\Http::timeout(10)->post($fastapi_url . '/predict', $payload);
                if ($response->successful()) {
                    $data = $response->json();
                    
                    $prob_b = ($data['model_b']['fraud_probability'] ?? $data['fraud_probability'] ?? 0) * 100;
                    $prob_a = ($data['model_a']['fraud_probability'] ?? 0) * 100;
                    $weak_score = $record->weak_score ?? 0;
                    
                    $max_prob = max($prob_b, $prob_a);
                    
                    if ($max_prob >= 75) {
                        $final_alert = "High";
                    } elseif ($weak_score >= 4) {
                        $final_alert = "High";
                    } else {
                        $final_alert = $record->combined_fraud_status;
                    }
                    
                    $record->final_alert = $final_alert;
                    if (isset($data['scores'])) {
                        $record->sentiment_scaled = $data['scores']['sentiment_scaled'] ?? null;
                        $record->risk_words_scaled = $data['scores']['risk_words_scaled'] ?? null;
                        $record->readability_scaled = $data['scores']['readability_scaled'] ?? null;
                    }
                    $record->save();
                    
                    $this->line("Synced record {$record->kode} ({$record->tahun}): Final Alert = {$final_alert} (Max Prob: " . round($max_prob, 2) . "%, Weak: {$weak_score})");
                    $successCount++;
                } else {
                    $this->error("Failed to predict for {$record->kode} ({$record->tahun}): " . $response->body());
                }
            } catch (\Exception $e) {
                $this->error("Error predicting for {$record->kode} ({$record->tahun}): " . $e->getMessage());
            }
        }
        
        $this->info("Successfully synced {$successCount} of " . $records->count() . " records.");
    }
}
