package ch.loyly.sauna

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity

/**
 * Health Connect requires an entry point that explains why the app asks
 * for health permissions. Löyly's explanation is the first-run text in
 * [MainActivity], so this activity simply forwards there.
 */
class PermissionsRationaleActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        startActivity(
            Intent(this, MainActivity::class.java)
                .putExtra(MainActivity.EXTRA_SHOW_PRIVACY, true)
        )
        finish()
    }
}
