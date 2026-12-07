// Jembatan pesan Flutter <-> Unity.
// Flutter memanggil: sendToUnity('AgroBridge', 'OnFlutterMessage', json)            (flutter_embed_unity)
//               atau unityWidgetController.postMessage('AgroBridge', 'OnFlutterMessage', json) (flutter_unity_widget).
// Unity mengirim lewat SendToFlutter.Send (flutter_embed_unity) atau UnityMessageManager (flutter_unity_widget).
// Keduanya dicari dengan reflection, sehingga proyek tetap bisa dikompilasi dan dicoba (mode demo)
// sebelum paket Flutter mana pun diimpor.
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
        public event Action<string> CommandReceived; // clear | pause | resume | demo | eco | normal

        object _manager;
        MethodInfo _send;

        /// <summary>true bila berjalan di dalam aplikasi Flutter (paket jembatan Flutter tersedia).</summary>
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
            var asms = AppDomain.CurrentDomain.GetAssemblies();
            // flutter_embed_unity: static SendToFlutter.Send(string)
            foreach (var asm in asms)
            {
                var t = asm.GetType("SendToFlutter");
                if (t == null)
                {
                    try
                    {
                        foreach (var c in asm.GetTypes())
                            if (c.Name == "SendToFlutter") { t = c; break; }
                    }
                    catch (ReflectionTypeLoadException) { }
                }
                var m = t?.GetMethod("Send", BindingFlags.Public | BindingFlags.Static, null, new[] { typeof(string) }, null);
                if (m == null) continue;
                _manager = null;
                _send = m;
                return;
            }
            // flutter_unity_widget: UnityMessageManager.Instance.SendMessageToFlutter(string)
            foreach (var asm in asms)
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
                    case "lang":
                        Loc.SetLang(JsonUtility.FromJson<LangMsg>(json).lang);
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
            if (!SendJson(json) && !(msg is FrameOutMsg)) Debug.Log("[AgroBridge] -> Flutter: " + json);
        }

        /// <summary>Kirim pesan yang sudah berupa JSON (mis. frame yang disiapkan di thread latar). Thread utama saja.</summary>
        public bool SendJson(string json)
        {
            if (_send == null) return false;
            try
            {
                _send.Invoke(_manager, new object[] { json });
                return true;
            }
            catch (Exception e)
            {
                Debug.LogWarning("[AgroBridge] gagal mengirim ke Flutter: " + e.Message);
                return false;
            }
        }
    }
}
