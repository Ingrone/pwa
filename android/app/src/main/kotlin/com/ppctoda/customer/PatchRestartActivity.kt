package com.ppctoda.customer

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.os.Message
import android.os.Messenger
import android.os.RemoteException

// A separate, private process keeps a visible activity alive through the cold start.
class PatchRestartActivity : Activity() {
    private var requested = false
    private var relaunched = false
    private val main = Handler(Looper.getMainLooper())

    @Suppress("DEPRECATION")
    override fun onResume() {
        super.onResume()
        if (requested) return
        requested = true
        val stop = intent.getParcelableExtra<Messenger>("stop")
        if (stop == null) {
            finish()
            return
        }
        try {
            stop.binder.linkToDeath({ main.post { relaunch() } }, 0)
            stop.send(Message.obtain())
        } catch (_: RemoteException) {
            relaunch()
        }
    }

    private fun relaunch() {
        if (relaunched || isFinishing || isDestroyed) return
        relaunched = true
        startActivity(Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
        })
        finish()
    }
}
