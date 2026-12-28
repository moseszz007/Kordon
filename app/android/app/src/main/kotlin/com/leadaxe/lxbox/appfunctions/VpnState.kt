package com.leadaxe.lxbox.appfunctions

import androidx.appfunctions.AppFunctionSerializable

/** The state of the Kordon VPN tunnel. */
@AppFunctionSerializable(isDescribedByKDoc = true)
data class VpnState(
    /** The tunnel state: one of "stopped", "starting", "started" or "stopping". */
    val status: String,
)
