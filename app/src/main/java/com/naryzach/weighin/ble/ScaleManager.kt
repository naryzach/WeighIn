package com.naryzach.weighin.ble

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothGattDescriptor
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.ParcelUuid
import androidx.core.content.ContextCompat
import com.naryzach.weighin.core.BroadcastReader
import com.naryzach.weighin.core.RenphoProtocol
import com.naryzach.weighin.core.ScaleDriver
import com.naryzach.weighin.core.ScaleDrivers
import com.naryzach.weighin.core.StandardScaleProtocol
import com.naryzach.weighin.core.UnitSystem
import com.naryzach.weighin.core.Units
import com.naryzach.weighin.core.VitafitProtocol
import com.naryzach.weighin.core.VitafitScaleDriver
import com.naryzach.weighin.core.WeighInMachine
import com.naryzach.weighin.core.WeighInResult
import com.naryzach.weighin.core.XiaomiScaleDriver
import com.naryzach.weighin.core.XiaomiScaleProtocol
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID

sealed interface ScaleState {
    /** Not listening for the scale. */
    data object Idle : ScaleState
    data object BluetoothOff : ScaleState
    data object NeedsPermission : ScaleState

    /** Scanning for the paired scale; it only advertises while someone stands on it. */
    data object Searching : ScaleState
    data object Connecting : ScaleState
    data class Weighing(val kg: Double, val stable: Boolean) : ScaleState
    data class Measuring(val kg: Double) : ScaleState
    data class Finished(val result: WeighInResult) : ScaleState
    data class Failed(val message: String) : ScaleState
}

data class FoundDevice(
    val address: String,
    val name: String?,
    val rssi: Int,
    val hasScaleService: Boolean,
    val brandHint: String? = null,
) {
    val likely: Boolean get() = brandHint != null || hasScaleService
}

/**
 * Finds the scale, talks to it and turns the conversation into weigh-ins. Everything runs on the main thread
 * (Bluetooth callbacks are posted over); the pure parts live in [VitafitProtocol] and [WeighInMachine].
 *
 * Two jobs: [startListening] waits for the paired scale to wake up when someone steps on it and then runs a
 * weigh-in; [startDiscovery] lists nearby Bluetooth devices so the scale can be picked during setup.
 */
@SuppressLint("MissingPermission") // every entry point checks hasPermissions() first
class ScaleManager(private val context: Context) {
    private val main = Handler(Looper.getMainLooper())
    private val adapter: BluetoothAdapter? = context.getSystemService(BluetoothManager::class.java)?.adapter

    private val _state = MutableStateFlow<ScaleState>(ScaleState.Idle)
    val state: StateFlow<ScaleState> = _state.asStateFlow()

    private val _results = MutableSharedFlow<WeighInResult>(extraBufferCapacity = 4)
    /** One value per finished weigh-in, whether or not the screen is looking. */
    val results: SharedFlow<WeighInResult> = _results.asSharedFlow()

    private val _found = MutableStateFlow<List<FoundDevice>>(emptyList())
    val found: StateFlow<List<FoundDevice>> = _found.asStateFlow()

    private val _log = MutableStateFlow<List<String>>(emptyList())
    /** Raw traffic and events, newest last; shown on the diagnostics screen so an unknown scale can be investigated. */
    val log: StateFlow<List<String>> = _log.asStateFlow()

    private var targetAddress: String? = null
    private var targetName: String? = null
    var units: UnitSystem = UnitSystem.METRIC
    private var listening = false
    private var discovering = false
    private var scanning = false

    private var gatt: BluetoothGatt? = null
    private var activeDriver: ScaleDriver = VitafitScaleDriver
    private var machine = WeighInMachine(units)
    private var assembler = VitafitProtocol.Assembler()
    private var simulating = false
    private var cooldownUntil = 0L

    /** A weigh-in from a scale that only broadcasts is going on. */
    private var broadcasting = false
    private val broadcasts = BroadcastReader()

    private val writeQueue = ArrayDeque<ByteArray>()
    private var writeCharacteristic: BluetoothGattCharacteristic? = null
    private var writing = false

    // ---- public API -------------------------------------------------------------------------------------------

    fun hasPermissions(): Boolean = requiredPermissions().all {
        ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
    }

    fun isBluetoothOn(): Boolean = adapter?.isEnabled == true

    /** Wait for the scale with this address (or, failing that, this name) and weigh whoever steps on it. */
    fun startListening(address: String?, name: String?, units: UnitSystem = this.units) {
        this.units = units
        if (address == null && name == null) return
        targetAddress = address
        targetName = name
        if (listening) { refresh(); return }
        listening = true
        log("evt", "listening for ${name ?: address} (${Units.weightUnit(units)})")
        beginSearch()
    }

    /** Looks again at permissions and Bluetooth (after the user has been asked) and resumes searching if it can. */
    fun refresh() {
        if (listening && gatt == null && !simulating) beginSearch()
    }

    fun stopListening() {
        listening = false
        if (!discovering) stopScan()
        if (!simulating) teardown()
        if (_state.value !is ScaleState.Finished) _state.value = ScaleState.Idle
    }

    /** After the screen has shown a result: go back to waiting for the next weigh-in. */
    fun acknowledge() {
        if (_state.value is ScaleState.Finished || _state.value is ScaleState.Failed) {
            _state.value = if (listening) ScaleState.Searching else ScaleState.Idle
            if (listening) beginSearch()
        }
    }

    fun startDiscovery() {
        if (!checkReady()) return
        discovering = true
        _found.value = emptyList()
        startScan()
    }

    fun stopDiscovery() {
        discovering = false
        if (!listening) stopScan()
    }

    fun clearLog() { _log.value = emptyList() }

    /** A weigh-in without a scale, fed through the same pipeline as the real thing (diagnostics screen). */
    fun simulate(kg: Double = 72.4, ohm: Int = 468, slowdown: Int = 1) {
        if (_state.value !is ScaleState.Idle && _state.value !is ScaleState.Searching && _state.value !is ScaleState.Finished && _state.value !is ScaleState.Failed) return
        simulating = true
        log("evt", "simulated weigh-in $kg kg, $ohm ohm")
        startSession()
        fun weightFrame(v: Double, flag: Int): ByteArray {
            val raw = Math.round(v * 100).toInt()
            return VitafitProtocol.scaleFrame(
                VitafitProtocol.TYPE_WEIGHT,
                byteArrayOf(flag.toByte(), 0, 0, 0x21, (raw shr 8).toByte(), raw.toByte()),
            )
        }
        val steps = ArrayList<Pair<Long, ByteArray>>()
        var t = 600L * slowdown
        for (v in listOf(kg + 9.0, kg + 4.0, kg + 1.2, kg - 0.3, kg + 0.1)) { steps += t to weightFrame(v, 1); t += 450L * slowdown }
        steps += t to weightFrame(kg, 2)
        t += 1800L * slowdown
        steps += t to VitafitProtocol.scaleFrame(
            VitafitProtocol.TYPE_IMPEDANCE, byteArrayOf(0, 0, 0, 0, 0, (ohm shr 8).toByte(), ohm.toByte()),
        )
        for ((delay, bytes) in steps) main.postDelayed({ if (simulating) onData(bytes) }, delay)
    }

    // ---- scanning ---------------------------------------------------------------------------------------------

    private fun beginSearch() {
        if (!checkReady()) return
        if (_state.value !is ScaleState.Connecting && _state.value !is ScaleState.Weighing && _state.value !is ScaleState.Measuring) {
            _state.value = ScaleState.Searching
        }
        startScan()
    }

    private fun checkReady(): Boolean {
        if (!hasPermissions()) { _state.value = ScaleState.NeedsPermission; return false }
        if (!isBluetoothOn()) { _state.value = ScaleState.BluetoothOff; return false }
        return true
    }

    private fun startScan() {
        val scanner = adapter?.bluetoothLeScanner ?: return
        if (scanning) return
        scanning = true
        runCatching {
            scanner.startScan(null, ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build(), scanCallback)
        }.onFailure { scanning = false; log("err", "scan failed: ${it.message}") }
    }

    private fun stopScan() {
        if (!scanning) return
        scanning = false
        runCatching { adapter?.bluetoothLeScanner?.stopScan(scanCallback) }
    }

    private val scanCallback = object : ScanCallback() {
        override fun onScanResult(callbackType: Int, result: ScanResult) { main.post { onScan(result) } }
        override fun onBatchScanResults(results: MutableList<ScanResult>) { main.post { results.forEach(::onScan) } }
        override fun onScanFailed(errorCode: Int) { main.post { scanning = false; log("err", "scan failed, code $errorCode") } }
    }

    private fun onScan(r: ScanResult) {
        val address = r.device.address
        val name = r.scanRecord?.deviceName ?: r.device.name
        val serviceUuids = r.scanRecord?.serviceUuids?.map { it.uuid } ?: emptyList()
        val serviceData = r.scanRecord?.serviceData?.mapKeys { it.key.uuid } ?: emptyMap()
        val brand = ScaleDrivers.detectBrand(name, serviceUuids)
        val hasService = brand != null || serviceUuids.any { uuid ->
            uuid == VitafitScaleDriver.SERVICE || uuid == StandardScaleProtocol.SERVICE_WSS ||
                uuid == RenphoProtocol.SERVICE_FFE0 || uuid == RenphoProtocol.SERVICE_FAF0
        } || XiaomiScaleProtocol.isBroadcast(serviceData)

        if (discovering) {
            val d = FoundDevice(address, name, r.rssi, hasService, brand)
            _found.update { list ->
                (list.filterNot { it.address == address } + d)
                    .sortedWith(compareByDescending<FoundDevice> { it.likely }.thenByDescending { it.rssi })
                    .take(150)
            }
        }
        if (listening && gatt == null && !simulating && System.currentTimeMillis() >= cooldownUntil) {
            val match = address == targetAddress || (targetAddress == null && name != null && name == targetName)
            if (match && !readBroadcast(serviceData, name ?: address)) connect(r.device)
        }
    }

    /** Reads a scale that broadcasts its weight. Returns false when it has to be connected to instead. */
    private fun readBroadcast(serviceData: Map<UUID, ByteArray>, name: String): Boolean {
        val step = broadcasts.take(serviceData)
        if (step is BroadcastReader.Step.Read) {
            log("adv", "$name: " + serviceData.values.joinToString { VitafitProtocol.hex(it) })
            if (!broadcasting) {
                startSession()
                broadcasting = true
            }
            apply(machine.onReading(step.reading, System.currentTimeMillis(), XiaomiScaleDriver))
        }
        // An advertisement can also come without the reading. That is no reason to connect in the middle of a weigh-in.
        return broadcasting || step != BroadcastReader.Step.Connect
    }

    // ---- connecting -------------------------------------------------------------------------------------------

    private fun connect(device: BluetoothDevice) {
        stopScan()
        _state.value = ScaleState.Connecting
        log("evt", "connecting to ${device.address}")
        startSession()
        gatt = device.connectGatt(context, false, gattCallback, BluetoothDevice.TRANSPORT_LE)
        main.postDelayed(connectTimeout, 12_000)
    }

    private val connectTimeout = Runnable {
        if (_state.value is ScaleState.Connecting) fail("Could not connect to the scale.")
    }

    private val tick = object : Runnable {
        override fun run() {
            apply(machine.onTick(System.currentTimeMillis()))
            if (!machine.isDone && (gatt != null || simulating || broadcasting)) main.postDelayed(this, 1000)
        }
    }

    private val sessionTimeout = Runnable {
        if (gatt != null || simulating || broadcasting) fail("The weigh-in took too long.")
    }

    private fun startSession() {
        machine = WeighInMachine(units)
        assembler = VitafitProtocol.Assembler()
        writeQueue.clear()
        writing = false
        main.removeCallbacks(tick)
        main.removeCallbacks(sessionTimeout)
        main.postDelayed(tick, 1000)
        main.postDelayed(sessionTimeout, 50_000)
    }

    private fun teardown() {
        main.removeCallbacks(tick)
        main.removeCallbacks(sessionTimeout)
        main.removeCallbacks(connectTimeout)
        main.removeCallbacks(writeTimeout)
        writeQueue.clear()
        writeCharacteristic = null
        writing = false
        simulating = false
        broadcasting = false
        gatt?.let { g -> runCatching { g.disconnect() }; runCatching { g.close() } }
        gatt = null
        activeDriver = VitafitScaleDriver
    }

    private fun fail(message: String) {
        log("err", message)
        teardown()
        _state.value = ScaleState.Failed(message)
        if (listening) {
            cooldownUntil = System.currentTimeMillis() + 3_000
            main.postDelayed({ if (_state.value is ScaleState.Failed) acknowledge() }, 4_000)
        }
    }

    private val gattCallback = object : BluetoothGattCallback() {
        override fun onConnectionStateChange(g: BluetoothGatt, status: Int, newState: Int) {
            main.post {
                if (g !== gatt) { runCatching { g.close() }; return@post }
                log("evt", "connection state $newState (status $status)")
                when (newState) {
                    BluetoothProfile.STATE_CONNECTED -> g.discoverServices()
                    BluetoothProfile.STATE_DISCONNECTED -> onDisconnected()
                }
            }
        }

        override fun onServicesDiscovered(g: BluetoothGatt, status: Int) {
            main.post { if (g === gatt) onServices(g, status) }
        }

        override fun onDescriptorWrite(g: BluetoothGatt, d: BluetoothGattDescriptor, status: Int) {
            main.post {
                if (g !== gatt) return@post
                log("evt", "notifications enabled (status $status)")
                if (status != BluetoothGatt.GATT_SUCCESS) { fail("The scale refused notifications."); return@post }
                apply(machine.onConnected(activeDriver))
            }
        }

        override fun onCharacteristicWrite(g: BluetoothGatt, c: BluetoothGattCharacteristic, status: Int) {
            main.post { if (g === gatt) writeFinished() }
        }

        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic, value: ByteArray) {
            main.post { if (g === gatt) onData(value) }
        }

        @Deprecated("Replaced by the overload that carries the value (API 33)")
        override fun onCharacteristicChanged(g: BluetoothGatt, c: BluetoothGattCharacteristic) {
            if (Build.VERSION.SDK_INT < 33) { val v = c.value ?: return; main.post { if (g === gatt) onData(v) } }
        }
    }

    private fun onServices(g: BluetoothGatt, status: Int) {
        for (s in g.services) {
            log("evt", "service ${s.uuid}: " + s.characteristics.joinToString { "${it.uuid.toString().substring(4, 8)}/${propertyNames(it.properties)}" })
        }
        val serviceUuids = g.services.map { it.uuid }.toSet()
        val charUuids = g.services.flatMap { it.characteristics.map { c -> c.uuid } }.toSet()

        val match = ScaleDrivers.findDriver(serviceUuids, charUuids)
        if (match == null || status != BluetoothGatt.GATT_SUCCESS) {
            fail("This scale protocol is not recognized. See Diagnostics for service UUIDs.")
            return
        }

        val (driver, endpoints) = match
        activeDriver = driver
        log("evt", "matched scale driver: ${driver.name}")

        val service = g.getService(endpoints.serviceUuid)
        val notify = service?.getCharacteristic(endpoints.notifyUuid)
        val write = endpoints.writeUuid?.let { service?.getCharacteristic(it) }

        if (notify == null) {
            fail("Could not find notification characteristic for ${driver.name}.")
            return
        }
        writeCharacteristic = write
        main.removeCallbacks(connectTimeout)

        g.setCharacteristicNotification(notify, true)
        val cccd = notify.getDescriptor(UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"))
        val value = if (endpoints.isIndication || (notify.properties and BluetoothGattCharacteristic.PROPERTY_NOTIFY == 0))
            BluetoothGattDescriptor.ENABLE_INDICATION_VALUE else BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
        if (cccd == null) { fail("The scale has no notification descriptor."); return }
        if (Build.VERSION.SDK_INT >= 33) {
            g.writeDescriptor(cccd, value)
        } else {
            @Suppress("DEPRECATION")
            run {
                cccd.value = value
                g.writeDescriptor(cccd)
            }
        }

        endpoints.secondaryNotifyUuid?.let { secUuid ->
            val secChar = g.getService(StandardScaleProtocol.SERVICE_BCS)?.getCharacteristic(secUuid)
            if (secChar != null) {
                g.setCharacteristicNotification(secChar, true)
                val secCccd = secChar.getDescriptor(UUID.fromString("00002902-0000-1000-8000-00805f9b34fb"))
                secCccd?.let {
                    val secVal = if (endpoints.secondaryIsIndication) BluetoothGattDescriptor.ENABLE_INDICATION_VALUE else BluetoothGattDescriptor.ENABLE_NOTIFICATION_VALUE
                    if (Build.VERSION.SDK_INT >= 33) {
                        g.writeDescriptor(it, secVal)
                    } else {
                        @Suppress("DEPRECATION")
                        run {
                            it.value = secVal
                            g.writeDescriptor(it)
                        }
                    }
                }
            }
        }
    }

    private fun onDisconnected() {
        val state = _state.value
        when {
            state is ScaleState.Finished -> teardown()
            state is ScaleState.Measuring -> {
                // the scale dropped (or the user stepped off) while measuring impedance: keep the weight
                log("evt", "disconnected while measuring; keeping the weight")
                finish(WeighInResult(state.kg, null))
            }
            state is ScaleState.Connecting || state is ScaleState.Weighing -> fail("The scale disconnected before it finished weighing.")
            else -> teardown()
        }
    }

    // ---- traffic ----------------------------------------------------------------------------------------------

    private fun onData(bytes: ByteArray) {
        log("rx", VitafitProtocol.hex(bytes))
        if (activeDriver is VitafitScaleDriver) {
            for (frame in assembler.feed(bytes)) {
                val parsed = VitafitProtocol.parse(frame) ?: continue
                apply(machine.onFrame(parsed, System.currentTimeMillis()))
            }
        } else {
            val readings = activeDriver.parseData(bytes, units)
            for (r in readings) {
                apply(machine.onReading(r, System.currentTimeMillis(), activeDriver))
            }
        }
    }

    private fun apply(effects: List<WeighInMachine.Effect>) {
        for (e in effects) when (e) {
            is WeighInMachine.Effect.Send -> send(e.bytes)
            is WeighInMachine.Effect.Live -> _state.value = ScaleState.Weighing(e.kg, e.stable)
            is WeighInMachine.Effect.Measuring -> _state.value = ScaleState.Measuring(e.kg)
            is WeighInMachine.Effect.Done -> finish(e.result)
        }
    }

    private fun finish(result: WeighInResult) {
        log("evt", "done: ${result.kg} kg, impedance ${result.impedanceOhm}")
        main.removeCallbacks(tick)
        main.removeCallbacks(sessionTimeout)
        cooldownUntil = System.currentTimeMillis() + 20_000
        _state.value = ScaleState.Finished(result)
        _results.tryEmit(result)
        // let the scale hang up on its own for a moment so the last ack goes out, then let go
        main.postDelayed({ teardown() }, 800)
        if (listening) main.postDelayed({ if (_state.value is ScaleState.Finished) acknowledge() }, 6_000)
    }

    private fun send(bytes: ByteArray) {
        log("tx", VitafitProtocol.hex(bytes))
        if (gatt == null) return // simulation
        writeQueue.addLast(bytes)
        pumpWrites()
    }

    private val writeTimeout = Runnable { writing = false; pumpWrites() }

    private fun pumpWrites() {
        val g = gatt ?: return
        val c = writeCharacteristic ?: return
        if (writing) return
        val next = writeQueue.removeFirstOrNull() ?: return
        writing = true
        main.postDelayed(writeTimeout, 1500)
        val type = if (c.properties and BluetoothGattCharacteristic.PROPERTY_WRITE != 0)
            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT else BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
        val ok = if (Build.VERSION.SDK_INT >= 33) {
            g.writeCharacteristic(c, next, type) == BluetoothStatusCodes.SUCCESS
        } else {
            @Suppress("DEPRECATION") run { c.writeType = type; c.value = next; g.writeCharacteristic(c) }
        }
        if (!ok) { log("err", "write rejected"); writeFinished() }
    }

    private fun writeFinished() {
        main.removeCallbacks(writeTimeout)
        writing = false
        pumpWrites()
    }

    // ---- helpers ----------------------------------------------------------------------------------------------

    private fun log(kind: String, text: String) {
        val stamp = SimpleDateFormat("HH:mm:ss.SSS", Locale.US).format(Date())
        _log.update { (it + "$stamp $kind $text").takeLast(300) }
    }

    private fun propertyNames(p: Int): String = buildList {
        if (p and BluetoothGattCharacteristic.PROPERTY_READ != 0) add("R")
        if (p and BluetoothGattCharacteristic.PROPERTY_WRITE != 0) add("W")
        if (p and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE != 0) add("w")
        if (p and BluetoothGattCharacteristic.PROPERTY_NOTIFY != 0) add("N")
        if (p and BluetoothGattCharacteristic.PROPERTY_INDICATE != 0) add("I")
    }.joinToString("")

    companion object {
        fun requiredPermissions(): Array<String> =
            if (Build.VERSION.SDK_INT >= 31) arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
            else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)
    }
}
