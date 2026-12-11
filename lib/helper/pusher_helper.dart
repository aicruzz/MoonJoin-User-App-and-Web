import 'dart:convert';
import 'dart:developer';
import 'package:dart_pusher_channels/dart_pusher_channels.dart';
import 'package:get/get.dart';
import 'package:moonjoin/features/splash/controllers/splash_controller.dart';

/// OBSOLETE (P3a) -- kept only until the owner-approved Legacy Cleanup phase.
///
/// This helper connected to the RETIRED insecure path: `ws://` on port 6001 with a
/// hardcoded key and the removed PUBLIC channel `dm_location_{riderId}`. The backend
/// no longer broadcasts there (security slice S1). It has NO active callers: the order
/// tracking screen now uses `RiderLocationRealtime` (secure `wss` + the private
/// `private-order.{id}.rider-location` channel). Do not call it; do not revive it.
@Deprecated('Retired insecure public channel. Use RiderLocationRealtime (P3a).')
class PusherHelper{

  static PusherChannelsClient?  pusherClient;

  static Future<void> initializePusher() async{
    PusherChannelsOptions testOptions = PusherChannelsOptions.fromHost(
      host: Get.find<SplashController>().configModel?.websocketUrl ?? '192.168.1.62',
      scheme: 'ws',
      key: '6ammart',
      port: 6001,
    );

    pusherClient = PusherChannelsClient.websocket(
      options: testOptions,
      connectionErrorHandler: (exception, trace, refresh) async {
        log('=================$exception');
        refresh();
      },
    );

    await pusherClient?.connect();


    String? pusherChannelId =  pusherClient?.channelsManager.channelsConnectionDelegate.socketId;
      if(pusherChannelId != null){
        log('=================Pusher Connected');
      }


     pusherClient?.lifecycleStream.listen((event) {
       log('=================Pusher DisConnected');
     });


  }

  // late PrivateChannel pusherDriverLocation;
  late PublicChannel? publicChannel;

  void pusherDriverStatus({required String deliverymanId, required Function(RecordLocationBodyModel) onLocationReceived}){

    String channel = 'dm_location_$deliverymanId';

    log('========channel is: $channel');

    // _publicChannel = pusherClient!.publicChannel('pusher:subscribe');
    publicChannel = pusherClient!.publicChannel(channel);

    // _publicChannel.subscribe();
    publicChannel?.subscribeIfNotUnsubscribed();
    // FIX: PublicChannel uses 'pusher:subscription_succeeded' event via bind()

    publicChannel?.bind('pusher:subscription_succeeded').listen((_) {
      log('=======Public Subscribed');
    });

    publicChannel?.bind('pusher:subscription_error').listen((error) {
      log('=======Public Subscription Failed: ${error.data}');
    });

    publicChannel?.bind(channel).listen((event) {
      log('===========pusherDriverStatus bind is: ${event.data}');
      onLocationReceived(RecordLocationBodyModel(
        latitude: jsonDecode(event.data)['latitude'],
        longitude: jsonDecode(event.data)['longitude'],
        location: jsonDecode(event.data)['location'],
      ));
    });


  }


  void pusherDisconnectPusher(){
    publicChannel?.unsubscribe();
    pusherClient?.disconnect();
  }


}

@Deprecated('Payload of the retired public channel. Use RiderLocationUpdate (P3a).')
class RecordLocationBodyModel {
  String? latitude;
  String? longitude;
  String? location;

  RecordLocationBodyModel({this.latitude, this.longitude, this.location});
}