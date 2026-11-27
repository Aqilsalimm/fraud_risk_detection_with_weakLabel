<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::table('ews_records', function (Blueprint $table) {
            $table->double('sentiment_scaled')->nullable()->after('sentiment');
            $table->double('risk_words_scaled')->nullable()->after('risk_words');
            $table->double('readability_scaled')->nullable()->after('readability');
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::table('ews_records', function (Blueprint $table) {
            $table->dropColumn(['sentiment_scaled', 'risk_words_scaled', 'readability_scaled']);
        });
    }
};
