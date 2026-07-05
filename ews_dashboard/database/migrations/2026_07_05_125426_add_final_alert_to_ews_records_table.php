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
            $table->string('final_alert', 50)->nullable()->after('combined_fraud_status');
            $table->index('final_alert');
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::table('ews_records', function (Blueprint $table) {
            $table->dropIndex(['final_alert']);
            $table->dropColumn('final_alert');
        });
    }
};
