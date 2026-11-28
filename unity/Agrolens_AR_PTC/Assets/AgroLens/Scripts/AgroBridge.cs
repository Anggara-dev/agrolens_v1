// Jembatan pesan Flutter <-> Unity.
// Flutter memanggil: unityWidgetController.postMessage('AgroBridge', 'OnFlutterMessage', json).
// Unity mengirim lewat UnityMessageManager (paket flutter_unity_widget) yang dicari dengan reflection,
// sehingga proyek tetap bisa dikompilasi dan dicoba (mode demo) sebelum paket itu diimpor.
using System;
using System.Reflection;
using UnityEngine;

namespace AgroLens.AR
{
    public class AgroBridge : MonoBehaviour
    {
        public static AgroBridge Instance { get; private set; }

        public event Action<SensorMsg> SensorReceived;
        public event Action<FrameResultMsg> FrameResultReceived;
        public event Action<ResultMsg> ResultReceived;
        public event Action<string> CommandReceived; // clear | pause | resume | demo

        object _manager;
        MethodInfo _send;

        /// <summary>true bila berjalan di dalam aplikasi Flutter (flutter_unity_widget tersedia).</summary>
        public bool Embedded => _send != null;

        void Awake()
        {
            Instance = this;
            gameObject.name = "AgroBridge"; // nama ini dipakai Flutter saat postMessage
            ResolveSender();
        }

        void Start() => Send(new OutMsg { type = "ready" });

        void ResolveSender()
        {
            foreach (var asm in AppDomain.CurrentDomain.GetAssemblies())
            {
                var t = asm.GetType("FlutterUnityIntegration.UnityMessageManager") ?? asm.GetType("UnityMessageManager");
                if (t == null) continue;
                var inst = t.GetProperty("Instance", BindingFlags.Public | BindingFlags.Static | BindingFlags.FlattenHierarchy);
                _manager = inst?.GetValue(null);
                _send = t.GetMethod("SendMessageToFlutter", new[] { typeof(string) });
                if (_manager == null) _send = null;
                break;
            }
        }

        /// <summary>Dipanggil Flutter.</summary>
        public void OnFlutterMessage(string json)
        {
            if (string.IsNullOrEmpty(json)) return;
            try
            {
                var type = JsonUtility.FromJson<Envelope>(json).type;
                switch (type)
                {
                    case "sensor":
                        SensorReceived?.Invoke(JsonUtility.FromJson<SensorMsg>(json));
                        break;
                    case "frame_result":
                        FrameResultReceived?.Invoke(JsonUtility.FromJson<FrameResultMsg>(json));
                        break;
                    case "validated":
                        ResultReceived?.Invoke(JsonUtility.FromJson<ResultMsg>(json));
                        break;
                    default:
                        CommandReceived?.Invoke(type);
                        break;
                }
            }
            catch (Exception e)
            {
                Debug.LogWarning($"[AgroBridge] pesan tidak valid: {e.Message}\n{json}");
            }
        }

        public void Send(object msg)
        {
            var json = JsonUtility.ToJson(msg);
            if (_send != null)
            {
                try
                {
                    _send.Invoke(_manager, new object[] { json });
                    return;
                }
                catch (Exception e)
                {
                    Debug.LogWarning("[AgroBridge] gagal mengirim ke Flutter: " + e.Message);
                }
            }
            if (!(msg is FrameOutMsg)) Debug.Log("[AgroBridge] -> Flutter: " + json);
        }
    }
}
