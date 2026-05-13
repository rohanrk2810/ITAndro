# Razorpay checkout: its classes are reached by reflection and its callbacks by name, so R8 must keep them.
-keepattributes *Annotation*
-dontwarn com.razorpay.**
-keep class com.razorpay.** {*;}
-optimizations !method/inlining/
-keepclasseswithmembers class * {
  public void onPayment*(...);
}
# Optional Google Pay classes the Razorpay SDK refers to but does not ship.
-dontwarn com.google.android.apps.nbu.paisa.inapp.client.api.**
-dontwarn proguard.annotation.**
