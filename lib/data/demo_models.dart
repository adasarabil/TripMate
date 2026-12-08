import '../models/app_user.dart';

export '../models/app_user.dart';
export '../models/city_stop.dart';
export '../models/group.dart' show Group;
export '../models/trip.dart';

typedef DemoUser = AppUser;

const demoUsers = <String, DemoUser>{
  'ada': DemoUser(
    id: 'ada',
    username: 'adasarabil',
    displayName: 'Ada Derviş Sarabil',
    email: 'ada@example.com',
  ),
  'naz': DemoUser(
    id: 'naz',
    username: 'nazzagli',
    displayName: 'Naz Zağlı',
    email: 'naz@example.com',
  ),
  'ata': DemoUser(
    id: 'ata',
    username: 'atabalci',
    displayName: 'Ata Balcı',
    email: 'ata@example.com',
  ),
  'emre': DemoUser(
    id: 'emre',
    username: 'emretutal',
    displayName: 'Emre Tutal',
    email: 'emre@example.com',
  ),
  'arda': DemoUser(
    id: 'arda',
    username: 'ardakoculu',
    displayName: 'Arda Koçulu',
    email: 'arda@example.com',
  ),
  'demo-elif': DemoUser(
    id: 'demo-elif',
    username: 'demoelif',
    displayName: 'Elif',
    email: 'elif@example.com',
  ),
};
